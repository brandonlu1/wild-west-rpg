-- Tests for TradeService's Escrow: a trade swaps everything or nothing, and
-- no crash, leave, failed save or failed write duplicates or loses an item.
-- The vault's dupe-hunting script, as a unit test: at every point where a
-- real server yields (each save and the trade key's write), every outcome is
-- tried (it works, it fails before writing, it writes and then fails, the
-- server crashes, a player leaves, an autosave lands). What was saved is then
-- loaded again and settled, and every serial must be in exactly one place.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Model = require(ReplicatedStorage.Shared.Inventory.Model)
	local Storage = require(ReplicatedStorage.Shared.Tables.Storage)
	local TradeStore = require(ServerScriptService.Server.Cloud.TradeStore)
	local Escrow = require(ServerScriptService.Server.Services.Trading.TradeService.Escrow)
	local expect = t.expect

	local CATALOG = {
		Hat = { name = "Hat", kind = "Gear", slot = "Hat", rarity = "Common" },
		Boots = { name = "Boots", kind = "Gear", slot = "Boots", rarity = "Rare" },
		Ore = { name = "Ore", kind = "Material", rarity = "Common", stack = 10 },
	}
	local SLOTS = {
		order = { "Hat", "Boots" },
		info = {
			Hat = { label = "Hat", group = "gear", look = true, level = 1 },
			Boots = { label = "Boots", group = "gear", look = true, level = 1 },
		},
	}
	local BAG_SLOTS = 2 -- small, so B's side spills into overflow
	local limits = table.clone(Storage)
	limits.BAG_BASE = BAG_SLOTS
	local M = Model.make(CATALOG, SLOTS, limits)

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

	-- A player's save: inventory and the "trades" section, as one table.
	local function newSave(grants, serials)
		local inventory = M.new()
		for _, grant in grants do
			M.grant(inventory, grant[1], grant[2], "loot:test", 0, serials)
		end
		return { inventory = inventory, trades = Escrow.newSection() }
	end

	-- A player on a server: `live` is the loaded save, `durable` what the cloud holds.
	local function joined(userId, save)
		return { UserId = userId, live = deepCopy(save), durable = deepCopy(save), gone = false }
	end

	local function save(player)
		player.durable = deepCopy(player.live)
	end

	-- Ports over the fake players; `atYield(kind, player?)` runs at each yield
	-- and answers how the call goes: "ok", "fail" (nothing written) or "landed"
	-- (written, then reported failed).
	local function portsFor(world, atYield)
		return {
			section = function(player)
				return if player.gone then nil else player.live.trades
			end,
			canWrite = function(player)
				return not player.gone
			end,
			saveNow = function(player)
				if player.gone then
					return false
				end
				local how = atYield("save", player)
				if player.gone then
					return false
				end
				if how == "ok" or how == "landed" then
					save(player)
				end
				return how == "ok"
			end,
			dirty = function() end,
			detach = function(player, serial)
				if player.gone then
					return nil, "not loaded"
				end
				return M.detach(player.live.inventory, serial)
			end,
			receive = function(player, loose)
				if player.gone then
					return nil, "not loaded"
				end
				return M.receive(player.live.inventory, loose)
			end,
			settle = function(id, proposal)
				local how = atYield("settle", nil)
				if how == "fail" then
					return nil, "502"
				end
				local record = world.trades:settle(id, proposal)
				if how == "landed" then
					return nil, "502 after write"
				end
				return record, nil
			end,
			now = function()
				return 0
			end,
			warn = function(text)
				table.insert(world.warnings, text)
			end,
		}
	end

	-- Every serial a save holds (bag, worn, overflow) and whatever waits in escrow.
	local function holdings(saved)
		local held, waiting = {}, 0
		for id in saved.inventory.items do
			held[id] = (held[id] or 0) + 1
		end
		for _, entry in saved.inventory.overflow do
			if entry.id then
				held[entry.id] = (held[entry.id] or 0) + 1
			end
		end
		for _ in saved.trades.escrow do
			waiting += 1
		end
		return held, waiting
	end

	-- Loads a player again from what the cloud holds and settles until nothing waits.
	local function reload(world, player)
		local fresh = joined(player.UserId, player.durable)
		local ports = portsFor(world, function()
			return "ok"
		end)
		for _ = 1, 3 do
			if Escrow.settle(ports, fresh) == 0 then
				break
			end
		end
		return fresh
	end

	-- After everything settles: each serial in exactly one save, and either both
	-- sides swapped or neither did.
	local function checkSettled(label, a, b, fromA, fromB)
		local heldA, waitingA = holdings(a.live)
		local heldB, waitingB = holdings(b.live)
		if waitingA + waitingB > 0 then
			error(`{label}: escrow still waiting after settling`)
		end
		for _, serial in table.move(fromA, 1, #fromA, #fromB + 1, table.clone(fromB)) do
			local count = (heldA[serial] or 0) + (heldB[serial] or 0)
			if count ~= 1 then
				error(`{label}: {serial} held {count} times`)
			end
		end
		local swapped = heldB[fromA[1]] ~= nil
		for _, serial in fromA do
			if (heldB[serial] ~= nil) ~= swapped then
				error(`{label}: only part of A's side moved`)
			end
		end
		for _, serial in fromB do
			if (heldA[serial] ~= nil) ~= swapped then
				error(`{label}: one side moved without the other`)
			end
		end
		return swapped
	end

	-- One scenario: at the i-th yield, `events[i]` happens first, then the call
	-- goes `outcomes[i]`; `after` happens once the commit returns.
	local function run(events, outcomes, after)
		local aSerials, bSerials = 0, 0
		local saveA = newSave({ { "Hat", 1 }, { "Ore", 5 } }, function()
			aSerials += 1
			return "a" .. aSerials
		end)
		local saveB = newSave({ { "Boots", 1 }, { "Ore", 7 } }, function()
			bSerials += 1
			return "b" .. bSerials
		end)
		local world = { trades = TradeStore.new({ store = TradeStore.memoryStore() }), warnings = {} }
		local a, b = joined(1, saveA), joined(2, saveB)
		local fromA, fromB = table.clone(saveA.inventory.bag), { saveB.inventory.bag[1] }
		local crashed = false
		local step = 0
		local function happen(event)
			if event == "save a" then
				save(a)
			elseif event == "save b" then
				save(b)
			elseif event == "leave a" and not a.gone then
				save(a)
				a.gone = true
			elseif event == "leave b" and not b.gone then
				save(b)
				b.gone = true
			elseif event == "crash" then
				crashed = true
				error(CRASH)
			elseif event == "save a, crash" then
				happen("save a")
				happen("crash")
			elseif event == "save b, crash" then
				happen("save b")
				happen("crash")
			end
		end
		local ports = portsFor(world, function()
			step += 1
			happen(events[step] or "none")
			return outcomes[step] or "ok"
		end)
		local function lines(player, serials)
			local out = {}
			for _, serial in serials do
				local record = player.live.inventory.items[serial]
				table.insert(out, { serial = serial, key = record.key, count = record.count })
			end
			return out
		end
		local swap = { id = "trade1", a = a, b = b, fromA = lines(a, fromA), fromB = lines(b, fromB) }
		local ran, outcome = pcall(Escrow.commit, ports, swap)
		if not ran and outcome ~= CRASH then
			error(outcome, 0)
		end
		if not crashed then
			pcall(happen, after)
		end
		-- Players still here settle on this server (settleLater); the rest load again.
		local settled = {}
		for _, player in { a, b } do
			if crashed or player.gone then
				settled[player] = reload(world, player)
			else
				local live = portsFor(world, function()
					return "ok"
				end)
				Escrow.settle(live, player)
				settled[player] = player
			end
		end
		return settled[a], settled[b], fromA, fromB, if ran then outcome else "crashed", step
	end

	t.test("a clean trade swaps both sides by serial", function()
		local a, b, fromA, fromB, outcome = run({}, {}, "none")
		expect.equal(outcome, "done")
		expect.truthy(checkSettled("clean", a, b, fromA, fromB))
		expect.equal(a.live.trades.recent[1], "trade1")
		expect.equal(#b.live.inventory.overflow, 1) -- B's bag of 2 took 2, kept 1: one waits in overflow
	end)

	t.test("a failed save before the decision cancels with nothing moved", function()
		local a, b, fromA, fromB, outcome = run({}, { "ok", "fail" }, "none")
		expect.equal(outcome, "cancelled")
		expect.falsy(checkSettled("save fails", a, b, fromA, fromB))
	end)

	t.test("a lost write is settled later the way the key says", function()
		local a, b, fromA, fromB, outcome = run({}, { "ok", "ok", "landed" }, "none")
		expect.equal(outcome, "unsettled")
		expect.truthy(checkSettled("landed", a, b, fromA, fromB))
		local a2, b2, fromA2, fromB2, outcome2 = run({}, { "ok", "ok", "fail" }, "none")
		expect.equal(outcome2, "unsettled")
		expect.falsy(checkSettled("not written", a2, b2, fromA2, fromB2))
	end)

	-- Every path: at each yield the commit reaches, each event and each outcome
	-- (a crash ends the path), then each ending (one save landing just before a
	-- crash is the classic dupe).
	t.test("no crash, leave, failed save or failed write dupes or loses an item", function()
		local EVENTS = { "none", "save a", "save b", "leave a", "leave b", "crash" }
		local OUTCOMES = { "ok", "fail", "landed" }
		local AFTER = { "none", "crash", "leave a", "leave b", "save a, crash", "save b, crash" }
		local runs, swaps, deepest = 0, 0, 0
		local function explore(events, outcomes)
			local steps = select(6, run(events, outcomes, "none"))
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
				local a, b, fromA, fromB = run(events, outcomes, after)
				if checkSettled(`{table.concat(path, ", ")}, then {after}`, a, b, fromA, fromB) then
					swaps += 1
				end
				runs += 1
			end
		end
		explore({}, {})
		expect.equal(deepest, 3) -- both saves and the key's write
		expect.truthy(runs > 1000)
		expect.truthy(swaps > 0 and swaps < runs) -- both endings were reached
	end)

	-- A record no inventory can take (here a retired item) is parked for support,
	-- warned, and its trade stops keeping the player from trading.
	t.test("an undeliverable record is parked for support, not left blocking", function()
		local world = { trades = TradeStore.new({ store = TradeStore.memoryStore() }), warnings = {} }
		local player = joined(1, newSave({ { "Hat", 1 } }, function()
			return "x1"
		end))
		local retired = { id = "z1", key = "Gone", count = 1, got = 0, from = "loot:x" }
		local hat = { id = "z2", key = "Hat", count = 1, got = 0, from = "loot:x" }
		player.live.trades.escrow.t9 = { partner = 2, give = { retired, hat }, at = 0 }
		local ports = portsFor(world, function()
			return "ok"
		end)
		expect.equal(Escrow.settle(ports, player), 0)
		expect.falsy(Escrow.pending(player.live.trades))
		expect.equal(#world.warnings, 1)
		expect.equal(player.live.trades.stuck[1].record.id, "z1")
		expect.equal(player.live.trades.stuck[1].trade, "t9")
		expect.equal(player.live.inventory.items.z2.key, "Hat") -- the rest still arrived
	end)

	t.test("the stuck list is bounded", function()
		local world = { trades = TradeStore.new({ store = TradeStore.memoryStore() }), warnings = {} }
		local player = joined(1, newSave({}, function()
			return "x"
		end))
		local give = {}
		for i = 1, 60 do
			table.insert(give, { id = "z" .. i, key = "Gone", count = 1, got = 0, from = "loot:x" })
		end
		player.live.trades.escrow.t10 = { partner = 2, give = give, at = 0 }
		Escrow.settle(portsFor(world, function()
			return "ok"
		end), player)
		expect.equal(#player.live.trades.stuck, 50)
		expect.equal(player.live.trades.stuck[50].record.id, "z60")
	end)

	t.test("repair keeps every entry that holds items", function()
		local section, fixes = Escrow.repair({ escrow = { good = { partner = 2, give = {} }, bad = 5 }, recent = "x", stuck = {} })
		expect.truthy(section.escrow.good)
		expect.equal(section.escrow.bad, nil)
		expect.equal(#section.recent, 0)
		expect.equal(#fixes, 2)
		local fresh = Escrow.repair(nil)
		expect.falsy(Escrow.pending(fresh))
	end)
end
