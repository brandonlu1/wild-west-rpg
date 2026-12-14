-- Tests for Economy.GiftDelivery: one paid gift ends up exactly once, with the
-- friend or back with its buyer, whatever save fails or server dies while it is
-- sent. Real Receipts and PlayerStore over a fake DataStore; at every point
-- where a real server yields (the buyer's save, the post to the friend's key)
-- every outcome is tried, then everyone is loaded again from what was stored.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local GiftDelivery = require(ReplicatedStorage.Shared.Economy.GiftDelivery)
	local Receipts = require(ReplicatedStorage.Shared.Economy.Receipts)
	local PlayerStore = require(ServerScriptService.Server.Cloud.PlayerStore)
	local expect = t.expect

	local BUYER, FRIEND, OTHER = 1, 2, 3
	local PASS = "DoubleXp"
	local CRASH = { "server crash" } -- thrown at a yield to stop the server dead

	local function deepCopy(value)
		if type(value) ~= "table" then
			return value
		end
		local out = {}
		for k, v in value do
			out[k] = deepCopy(v)
		end
		return out
	end

	local function newCloud()
		local values = {}
		local data = {}
		function data.UpdateAsync(_self, key, transform)
			local result = transform(deepCopy(values[key]))
			if result ~= nil then
				values[key] = deepCopy(result)
			end
			return result
		end
		return { values = values, data = data, clock = 1000 }
	end

	local function server(cloud, job)
		return PlayerStore.new({
			store = cloud.data,
			jobId = job,
			clock = function()
				return cloud.clock
			end,
			wait = function() end,
			tries = 1,
		})
	end

	local function join(store, userId)
		local data = store:load(PlayerStore.keyFor(userId))
		local book = Receipts.repair(data and data.purchases)
		-- closing: the server is shutting down, the save is readable but no longer written
		return { id = userId, store = store, live = { purchases = book }, gone = false, closing = false }
	end

	local function save(player, release)
		return player.store:save(PlayerStore.keyFor(player.id), player.live, release) == "ok"
	end

	local function mailFor(cloud, userId)
		local stored = cloud.values[PlayerStore.keyFor(userId)]
		return stored and stored.mail and stored.mail[PASS]
	end

	-- `atYield(kind)` runs at each yield and answers how the call goes: "ok",
	-- "fail" (nothing written) or "landed" (written, then reported failed).
	local function portsFor(store, atYield)
		return {
			book = function(player)
				return if player.gone then nil else player.live.purchases
			end,
			canWrite = function(player)
				return not (player.gone or player.closing)
			end,
			saveNow = function(player)
				local how = atYield("save", player)
				if player.gone or player.closing or how == "fail" then
					return false
				end
				return save(player) and how == "ok"
			end,
			dirty = function() end,
			post = function(to, pass, giftId)
				local how = atYield("post", nil)
				if how == "fail" then
					return "failed"
				end
				local posted = store:post(PlayerStore.keyFor(to), pass, giftId)
				return if how == "landed" then "failed" else posted
			end,
		}
	end

	local function calm()
		return "ok"
	end

	-- A buyer holding one paid gift, and a friend, both on server "s1".
	local function setUp()
		local cloud = newCloud()
		local store = server(cloud, "s1")
		local buyer, friend = join(store, BUYER), join(store, FRIEND)
		Receipts.addCredit(buyer.live.purchases, PASS, 700)
		save(buyer)
		save(friend)
		return cloud, store, buyer, friend
	end

	-- The dead server's locks go stale; the buyer joins again, parcels are
	-- delivered and whatever is still unsent is spent on someone else.
	local function settle(cloud, label)
		cloud.clock += PlayerStore.LOCK_SECONDS
		local store = server(cloud, "s2")
		local buyer = join(store, BUYER)
		local ports = portsFor(store, calm)
		GiftDelivery.resume(ports, buyer)
		GiftDelivery.send(ports, buyer, "again", PASS, OTHER)
		local owners = 0
		for _, userId in { FRIEND, OTHER } do
			if mailFor(cloud, userId) then
				owners += 1
			end
		end
		local unsent = Receipts.credit(buyer.live.purchases, PASS)
		if next(buyer.live.purchases.outbox) ~= nil then
			error(`{label}: a parcel is still waiting`)
		end
		if owners + unsent ~= 1 then
			error(`{label}: {owners} owners and {unsent} unsent from one paid gift`)
		end
		return owners, unsent, buyer
	end

	-- At the i-th yield `events[i]` happens first, then the call goes
	-- `outcomes[i]`; `after` happens once the send returns.
	local function run(events, outcomes, after)
		local cloud, store, buyer = setUp()
		local crashed, step = false, 0
		local function happen(event)
			if event == "autosave" and not buyer.gone then
				save(buyer)
			elseif event == "leave" and not buyer.gone then
				save(buyer, true)
				buyer.gone = true
			elseif event == "leave, never saved" then
				buyer.gone = true -- their last save fails
			elseif event == "shutdown, never saved" then
				buyer.closing = true
			elseif event == "crash" then
				crashed = true
				error(CRASH)
			elseif event == "autosave, crash" then
				happen("autosave")
				happen("crash")
			end
		end
		local ports = portsFor(store, function()
			step += 1
			happen(events[step] or "none")
			return outcomes[step] or "ok"
		end)
		local ran, result = pcall(GiftDelivery.send, ports, buyer, "gift1", PASS, FRIEND)
		if not ran and result ~= CRASH then
			error(result, 0)
		end
		local sendSteps = step
		if not crashed then
			pcall(happen, after)
			-- The service tries waiting parcels again while the server lives.
			pcall(GiftDelivery.resume, ports, buyer)
		end
		return cloud, sendSteps, if ran then result else "crashed"
	end

	t.test("a clean send puts the pass on the friend's key and uses the gift up", function()
		local cloud, _, result = run({}, {}, "leave")
		expect.equal(result, "sent")
		expect.equal(mailFor(cloud, FRIEND), "gift1")
		local owners, unsent = settle(cloud, "clean")
		expect.equal(owners, 1)
		expect.equal(unsent, 0)
	end)

	-- T47's gift edge: the pass reached the friend, the buyer's save did not.
	t.test("the buyer's last save never landing can't give them the gift again", function()
		local cloud, _, result = run({}, { "ok", "ok" }, "crash")
		expect.equal(result, "sent")
		local owners, unsent = settle(cloud, "buyer's save lost")
		expect.equal(owners, 1)
		expect.equal(unsent, 0)
	end)

	t.test("a failed save sends nothing and keeps the gift", function()
		local cloud, _, result = run({}, { "fail" }, "none")
		expect.equal(result, "unsaved")
		expect.equal(mailFor(cloud, FRIEND), nil)
	end)

	t.test("a friend's key that can't be written is tried again, never re-aimed", function()
		local _, store, buyer = setUp()
		local down = true
		local ports = portsFor(store, function(kind)
			return if kind == "post" and down then "fail" else "ok"
		end)
		expect.equal(GiftDelivery.send(ports, buyer, "gift1", PASS, FRIEND), "waiting")
		expect.equal(Receipts.credit(buyer.live.purchases, PASS), 0)
		expect.equal(GiftDelivery.send(ports, buyer, "gift2", PASS, FRIEND), "on its way")
		expect.equal(GiftDelivery.send(ports, buyer, "gift3", PASS, OTHER), "no gift")
		down = false
		expect.deepEqual(GiftDelivery.resume(ports, buyer), { { pass = PASS, to = FRIEND, result = "sent" } })
		expect.equal(next(buyer.live.purchases.outbox), nil)
	end)

	t.test("a second buyer for the same friend keeps their gift", function()
		local cloud, store, buyer = setUp()
		local rival = join(store, 4)
		Receipts.addCredit(rival.live.purchases, PASS, 900)
		local ports = portsFor(store, calm)
		expect.equal(GiftDelivery.send(ports, buyer, "gift1", PASS, FRIEND), "sent")
		expect.equal(GiftDelivery.send(ports, rival, "gift2", PASS, FRIEND), "taken")
		expect.equal(mailFor(cloud, FRIEND), "gift1")
		local count, level = Receipts.credit(rival.live.purchases, PASS)
		expect.equal(count, 1)
		expect.equal(level, 900)
	end)

	t.test("one delivery per buyer at a time, and resume leaves a parcel being saved alone", function()
		local _, store, buyer = setUp()
		local meanwhile = {}
		local ports
		ports = portsFor(store, function(kind)
			if kind == "save" then
				table.insert(meanwhile, GiftDelivery.send(ports, buyer, "gift2", PASS, OTHER))
				table.insert(meanwhile, #GiftDelivery.resume(ports, buyer))
			end
			return "ok"
		end)
		expect.equal(GiftDelivery.send(ports, buyer, "gift1", PASS, FRIEND), "sent")
		expect.deepEqual(meanwhile, { "busy", 0 })
	end)

	t.test("no crash, leave, failed save or failed write sends a gift twice or loses it", function()
		local EVENTS = { "none", "autosave", "leave", "leave, never saved", "shutdown, never saved", "crash" }
		local OUTCOMES = { "ok", "fail", "landed" }
		local AFTER = { "none", "crash", "leave", "leave, never saved", "shutdown, never saved", "autosave, crash" }
		local runs, delivered, kept, deepest = 0, 0, 0, 0
		local function explore(events, outcomes)
			local steps = select(2, run(events, outcomes, "none"))
			if steps > #events then
				for _, event in EVENTS do
					for _, outcome in (if event == "crash" then { "ok" } else OUTCOMES) do
						local moreEvents, moreOutcomes = table.clone(events), table.clone(outcomes)
						table.insert(moreEvents, event)
						table.insert(moreOutcomes, outcome)
						explore(moreEvents, moreOutcomes)
					end
				end
				return
			end
			deepest = math.max(deepest, steps)
			for _, after in AFTER do
				local path = {}
				for i, event in events do
					table.insert(path, `{event}/{outcomes[i]}`)
				end
				local cloud = run(events, outcomes, after)
				settle(cloud, `{table.concat(path, ", ")}, then {after}`)
				if mailFor(cloud, FRIEND) then
					delivered += 1
				else
					kept += 1
				end
				runs += 1
			end
		end
		explore({}, {})
		expect.equal(deepest, 2) -- the buyer's save and the post
		expect.truthy(runs > 100)
		expect.truthy(delivered > 0 and kept > 0) -- both endings were reached
	end)
end
