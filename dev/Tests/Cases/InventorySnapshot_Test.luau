-- Tests for ReplicatedStorage.Shared.Inventory.Snapshot: the server sends
-- the client's copy as changes (diff), and the client rebuilds it (apply).
-- Every case: apply(old, diff(old, new)) is exactly new, and old is untouched.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Model = require(ReplicatedStorage.Shared.Inventory.Model)
	local Snapshot = require(ReplicatedStorage.Shared.Inventory.Snapshot)
	local expect = t.expect

	local function ids()
		local n = 0
		return function()
			n += 1
			return "id" .. n
		end
	end

	-- Runs `change` on a fresh inventory and checks the patch rebuilds the new snapshot.
	local function roundTrip(prepare: (any, () -> string) -> (), change: (any, () -> string) -> ()): any
		local data, newId = Model.new(), ids()
		prepare(data, newId)
		local old = Model.snapshot(data, false)
		local frozen = Model.snapshot(data, false)
		change(data, newId)
		local new = Model.snapshot(data, true)
		local patch = Snapshot.diff(old, new)
		expect.deepEqual(Snapshot.apply(old, patch or {}), new)
		expect.deepEqual(old, frozen)
		return patch
	end

	local function nothing() end

	t.test("nothing changed: no patch at all", function()
		local data = Model.new()
		Model.grant(data, "CopperOre", 5, "test", 0, ids())
		expect.equal(Snapshot.diff(Model.snapshot(data, false), Model.snapshot(data, false)), nil)
	end)

	t.test("a loot drop that tops up a stack sends just its new count", function()
		local patch = roundTrip(function(data, newId)
			Model.grant(data, "CopperOre", 5, "test", 0, newId)
			Model.grant(data, "DrifterHat", 1, "test", 0, newId)
		end, function(data, newId)
			Model.grant(data, "CopperOre", 3, "test", 0, newId)
		end)
		expect.deepEqual(patch.items, { id1 = 8 })
		expect.equal(patch.bag, nil)
	end)

	t.test("using some of a stack sends just its new count", function()
		local patch = roundTrip(function(data, newId)
			Model.grant(data, "CopperOre", 5, "test", 0, newId)
		end, function(data)
			Model.remove(data, "id1", 2)
		end)
		expect.deepEqual(patch.items, { id1 = 3 })
		expect.equal(patch.bag, nil)
	end)

	t.test("a gear swap sends the one bag place that changed", function()
		local patch = roundTrip(function(data, newId)
			for _, key in { "DrifterHat", "WorkShirt", "CopperOre", "BlackStetson", "TrailDuster" } do
				Model.grant(data, key, 1, "test", 0, newId)
			end
			Model.equip(data, "id2", 99)
		end, function(data)
			Model.equip(data, "id5", 99) -- the shirt takes the duster's place
		end)
		expect.deepEqual(patch.bag, { put = { 4, "id2" } })
	end)

	t.test("a patch not made against the copy is refused with a reason", function()
		local data = Model.new()
		Model.grant(data, "CopperOre", 5, "test", 0, ids())
		local old = Model.snapshot(data, false)
		local new, reason = Snapshot.apply(old, { items = { elsewhere = 4 } })
		expect.equal(new, nil)
		expect.truthy(string.find(reason, "elsewhere", 1, true))
		new, reason = Snapshot.apply(old, { vault = { put = { 1, "id1" } } })
		expect.equal(new, nil)
		expect.truthy(string.find(reason, "vault", 1, true))
	end)

	t.test("only a count changing alone is sent bare; a record's other fields survive it", function()
		local old = { items = { a = { key = "CopperOre", count = 2, got = 1 } } }
		local topped = { key = "CopperOre", count = 5, got = 1 }
		expect.deepEqual(Snapshot.diff(old, { items = { a = topped } }), { items = { a = 5 } })
		expect.deepEqual((Snapshot.apply(old, { items = { a = 5 } }) :: any).items.a, topped)
		local regot = { key = "CopperOre", count = 5, got = 2 }
		expect.deepEqual(Snapshot.diff(old, { items = { a = regot } }), { items = { a = regot } })
	end)

	t.test("a field leaving the snapshot is refused, since a patch can't clear it", function()
		expect.equal((pcall(Snapshot.diff, { capacity = 30 }, {})), false)
	end)

	t.test("most of a list changing sends the whole list", function()
		local patch = roundTrip(function(data, newId)
			for _, key in { "CopperOre", "WorkShirt", "DrifterHat", "TrailDuster" } do
				Model.grant(data, key, 1, "test", 0, newId)
			end
		end, function(data)
			Model.move(data, "id1", 4)
		end)
		expect.deepEqual(patch.bag, { set = { "id2", "id3", "id4", "id1" } })
	end)

	t.test("a new record appends to the bag", function()
		local patch = roundTrip(function(data, newId)
			Model.grant(data, "DrifterHat", 1, "test", 0, newId)
		end, function(data, newId)
			Model.grant(data, "WorkShirt", 1, "test", 0, newId)
		end)
		expect.deepEqual(patch.bag, { append = { "id2" } })
	end)

	t.test("equipping, sorting, discarding and the vault round-trip", function()
		roundTrip(function(data, newId)
			for _, key in { "DrifterHat", "WorkShirt", "PossiblesBag", "CopperOre" } do
				Model.grant(data, key, 1, "test", 0, newId)
			end
		end, function(data)
			Model.equip(data, data.bag[3], 99) -- the bag: capacity and equipped change
			Model.sort(data)
			Model.remove(data, data.bag[1])
			Model.setLocked(data, data.bag[1], true)
			Model.toVault(data, data.bag[1], true)
		end)
	end)

	t.test("a removed record and lock are sent as false", function()
		local patch = roundTrip(function(data, newId)
			Model.grant(data, "DrifterHat", 1, "test", 0, newId)
			Model.setLocked(data, "id1", true)
		end, function(data)
			Model.remove(data, "id1")
		end)
		expect.equal(patch.items.id1, false)
		expect.equal(patch.locked.id1, false)
		expect.deepEqual(patch.bag, { remove = { "id1" } })
	end)

	t.test("a whole new inventory round-trips from empty", function()
		roundTrip(nothing, function(data, newId)
			for _, key in { "DrifterHat", "Peacekeeper", "CopperOre", "WorkShirt" } do
				Model.grant(data, key, 2, "test", 0, newId)
			end
			Model.equip(data, data.bag[1], 99)
		end)
	end)

	t.test("a sale sends just the serials that left the bag", function()
		local patch = roundTrip(function(data, newId)
			for _, key in { "DrifterHat", "WorkShirt", "CopperOre", "GoldPan" } do
				Model.grant(data, key, 1, "test", 0, newId)
			end
		end, function(data)
			Model.detach(data, "id2")
			Model.detach(data, "id4")
		end)
		expect.deepEqual(patch.bag, { remove = { "id2", "id4" } })
	end)
end
