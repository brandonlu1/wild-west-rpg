-- Tests for ServerScriptService.Server.Cloud.PlayerStore: the session lock
-- that stops two servers holding (and duplicating) one player's save.
-- Uses a fake DataStore and a hand-set clock; nothing touches the network.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local PlayerStore = require(ServerScriptService.Server.Cloud.PlayerStore)
	local expect = t.expect

	-- UpdateAsync like Roblox's: the transform gets the stored value, a nil
	-- return cancels the write. `failures` makes the next calls error.
	local function fakeStore()
		local store = { values = {}, failures = 0, calls = 0 }
		function store:UpdateAsync(key, transform)
			self.calls += 1
			if self.failures > 0 then
				self.failures -= 1
				error("502: fake outage")
			end
			local result = transform(self.values[key])
			if result ~= nil then
				self.values[key] = result
			end
			return result
		end
		return store
	end

	local function server(store, jobId, clock)
		return PlayerStore.new({
			store = store,
			jobId = jobId,
			clock = function()
				return clock.now
			end,
			wait = function() end,
			tries = 3,
		})
	end

	-- A first load of a new player takes the lock and returns no data.
	t.test("a new player loads as nil and takes the lock", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a = server(store, "A", clock)
		local data, status = a:load("k")
		expect.equal(status, "ok")
		expect.equal(data, nil)
		expect.equal(store.values.k.lock.job, "A")
	end)

	-- What one server saves, the next load gets back.
	t.test("save then release, and the next server loads it", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a, b = server(store, "A", clock), server(store, "B", clock)
		a:load("k")
		expect.equal(a:save("k", { gold = 5 }, true), "ok")
		local data, status = b:load("k")
		expect.equal(status, "ok")
		expect.equal(data.gold, 5)
	end)

	-- Another server can't load while the lock is fresh.
	t.test("a fresh lock keeps other servers out", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a, b = server(store, "A", clock), server(store, "B", clock)
		a:load("k")
		clock.now += PlayerStore.LOCK_SECONDS - 1
		local data, status = b:load("k")
		expect.equal(status, "locked")
		expect.equal(data, nil)
		expect.equal(store.values.k.lock.job, "A")
	end)

	-- A lock not refreshed for LOCK_SECONDS is a crashed server's; take it.
	t.test("a stale lock is taken over", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a, b = server(store, "A", clock), server(store, "B", clock)
		a:load("k")
		a:save("k", { gold = 7 }, false)
		clock.now += PlayerStore.LOCK_SECONDS
		local data, status = b:load("k")
		expect.equal(status, "ok")
		expect.equal(data.gold, 7)
		expect.equal(store.values.k.lock.job, "B")
	end)

	-- After a takeover the old server's saves are refused, not written.
	t.test("a server that lost the lock can't overwrite", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a, b = server(store, "A", clock), server(store, "B", clock)
		a:load("k")
		clock.now += PlayerStore.LOCK_SECONDS
		b:load("k")
		b:save("k", { gold = 1 }, false)
		expect.equal(a:save("k", { gold = 999 }, false), "lost")
		expect.equal(store.values.k.data.gold, 1)
	end)

	-- After releasing, even the same server must load again before saving.
	t.test("saving after release is refused", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a = server(store, "A", clock)
		a:load("k")
		a:save("k", { gold = 2 }, true)
		expect.equal(a:save("k", { gold = 3 }, false), "lost")
		expect.equal(store.values.k.data.gold, 2)
	end)

	-- A save refreshes the lock's time, so autosaves keep it fresh.
	t.test("each save refreshes the lock", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a, b = server(store, "A", clock), server(store, "B", clock)
		a:load("k")
		clock.now += PlayerStore.LOCK_SECONDS - 10
		a:save("k", {}, false)
		clock.now += PlayerStore.LOCK_SECONDS - 10
		local _, status = b:load("k")
		expect.equal(status, "locked")
	end)

	-- The same server may load its own locked key again (a quick rejoin).
	t.test("the lock's own server can load again", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a = server(store, "A", clock)
		a:load("k")
		local _, status = a:load("k")
		expect.equal(status, "ok")
	end)

	-- A gift is left on a friend's key while another server holds their save.
	t.test("mail is left without touching the save or the lock, and load hands it back", function()
		local store, clock = fakeStore(), { now = 1000 }
		local theirs, mine = server(store, "A", clock), server(store, "B", clock)
		theirs:load("k")
		theirs:save("k", { gold = 7 }, false)
		expect.equal(mine:post("k", "DoubleXp", "gift1"), "left")
		expect.equal(store.values.k.lock.job, "A")
		expect.equal(store.values.k.data.gold, 7)
		expect.equal(theirs:save("k", { gold = 8 }, true), "ok") -- their save keeps the mail
		local data, status, _, mail = mine:load("k")
		expect.equal(status, "ok")
		expect.equal(data.gold, 8)
		expect.deepEqual(mail, { DoubleXp = "gift1" })
	end)

	t.test("mail keeps the first of a name, and posting again changes nothing", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a = server(store, "A", clock)
		expect.equal(a:post("k", "DoubleXp", "gift1"), "left")
		expect.equal(a:post("k", "DoubleXp", "gift1"), "left")
		expect.equal(a:post("k", "DoubleXp", "gift2"), "taken")
		expect.equal(a:post("k", "FifthSlot", "gift3"), "left")
		expect.deepEqual(store.values.k.mail, { DoubleXp = "gift1", FifthSlot = "gift3" })
		store.failures = 3
		expect.equal(a:post("k", "VaultUnlock", "gift4"), "failed")
	end)

	t.test("a first post is refused by a save that already holds the thing", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a = server(store, "A", clock)
		a:load("k")
		a:save("k", { owns = true }, false)
		local function owns(data)
			return data.owns == true
		end
		expect.equal(a:post("k", "DoubleXp", "gift1", owns), "taken")
		expect.equal(store.values.k.mail, nil)
		a:save("k", { owns = false }, false)
		expect.equal(a:post("k", "DoubleXp", "gift1", owns), "left")
		a:save("k", { owns = true }, false) -- the gift itself now shows in their save
		expect.equal(a:post("k", "DoubleXp", "gift1", owns), "left")
	end)

	-- Errors are retried; a call that keeps failing reports "error".
	t.test("errors are retried, then reported", function()
		local store, clock = fakeStore(), { now = 1000 }
		local a = server(store, "A", clock)
		store.failures = 2
		local _, status = a:load("k")
		expect.equal(status, "ok")
		expect.equal(store.calls, 3)

		store.failures = 5
		expect.equal(a:save("k", {}, false), "error")
		store.failures = 0
	end)
end
