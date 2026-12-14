-- Tests for ServerScriptService.Server.Cloud.TradeStore: each trade's key
-- is decided by its first write and never changes after. Fake DataStore.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local TradeStore = require(ServerScriptService.Server.Cloud.TradeStore)
	local expect = t.expect

	-- UpdateAsync like Roblox's; `failures` makes the next calls error,
	-- `landThenFail` writes and then errors (an answer lost on the way back).
	local function fakeStore()
		local store = { values = {}, userIds = {}, failures = 0, landThenFail = 0, calls = 0 }
		function store:UpdateAsync(key, transform)
			self.calls += 1
			if self.failures > 0 then
				self.failures -= 1
				error("502: fake outage")
			end
			local result, userIds = transform(self.values[key])
			if result ~= nil then
				self.values[key] = result
				self.userIds[key] = userIds
			end
			if self.landThenFail > 0 then
				self.landThenFail -= 1
				error("502: answer lost")
			end
			return result
		end
		return store
	end

	local function storeOver(fake, tries)
		return TradeStore.new({ store = fake, wait = function() end, tries = tries or 3 })
	end

	local done = { state = "done", a = 11, b = 22, at = 1, fromA = {}, fromB = {} }
	local cancelled = { state = "cancelled", a = 22, b = 11, at = 2 }

	t.test("the first write decides and a later one gets it back", function()
		local fake = fakeStore()
		local store = storeOver(fake)
		expect.equal(store:settle("t1", done).state, "done")
		expect.equal(store:settle("t1", cancelled).state, "done")
		expect.equal(fake.values.trade_t1.state, "done")
		expect.deepEqual(fake.userIds.trade_t1, { 11, 22 })
	end)

	t.test("whichever comes first wins: a recovery's cancel stops a late commit", function()
		local store = storeOver(fakeStore())
		expect.equal(store:settle("t2", cancelled).state, "cancelled")
		expect.equal(store:settle("t2", done).state, "cancelled")
	end)

	t.test("errors are retried", function()
		local fake = fakeStore()
		fake.failures = 2
		local record, err = storeOver(fake):settle("t3", done)
		expect.equal(err, nil)
		expect.equal(record.state, "done")
		expect.equal(fake.calls, 3)
	end)

	-- A write that landed but whose answer was lost reads back on the retry.
	t.test("a write that landed but errored reads back the same", function()
		local fake = fakeStore()
		fake.landThenFail = 1
		local record = storeOver(fake):settle("t4", done)
		expect.equal(record.state, "done")
	end)

	t.test("past its tries it answers nil and an error", function()
		local fake = fakeStore()
		fake.failures = 5
		local record, err = storeOver(fake, 2):settle("t5", done)
		expect.equal(record, nil)
		expect.truthy(err)
		expect.equal(fake.calls, 2)
	end)

	t.test("Studio test ids (below 1) stay off the key's user ids", function()
		local fake = fakeStore()
		storeOver(fake):settle("t6", { state = "cancelled", a = -1, b = 22, at = 0 })
		expect.deepEqual(fake.userIds.trade_t6, { 22 })
	end)

	t.test("the memory store keeps the first write too", function()
		local store = TradeStore.new({ store = TradeStore.memoryStore() })
		expect.equal(store:settle("m1", cancelled).state, "cancelled")
		expect.equal(store:settle("m1", done).state, "cancelled")
	end)
end
