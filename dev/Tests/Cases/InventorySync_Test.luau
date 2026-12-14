-- Tests for ReplicatedStorage.Shared.Inventory.Sync with the real Model and
-- items: the device's copy matches the server's after join, rejoin, drops,
-- overflow, wearing gear, Vault moves and a lost message, and what a drop
-- costs on the wire before and after T50.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Model = require(ReplicatedStorage.Shared.Inventory.Model)
	local Sync = require(ReplicatedStorage.Shared.Inventory.Sync)
	local Items = require(ReplicatedStorage.Shared.Tables.Items)
	local WireSize = require(ReplicatedStorage.Shared.Net.WireSize)
	local expect = t.expect

	local ANY_LEVEL = 99
	local SERIAL_DIGITS = 32 -- the service's serials: a GUID's hex digits
	local FUZZ_STEPS = 600
	local FUZZ_SEEDS = { 1, 7, 2026 }
	-- What a drop may cost on the wire (WireSize: kind, rev and body), at most.
	local TOP_UP_BYTES_MOST = 80
	local NEW_STACK_BYTES_MOST = 160
	local GEAR_SWAP_BYTES_MOST = 200

	-- Serials as long as the real ones, so the sizes are honest; they repeat run to run.
	local function serials()
		local n = 0
		return function()
			n += 1
			return string.format("%0" .. SERIAL_DIGITS .. "x", n)
		end
	end

	-- One player's inventory on the server, and their device at the other end of the remote.
	type Session = { data: any, unlocked: boolean, newId: () -> string, sender: Sync.Sender, copy: Sync.Copy }

	local function session(data: any?, newId: (() -> string)?): Session
		return {
			data = data or Model.new(),
			unlocked = false,
			newId = newId or serials(),
			sender = Sync.sender(),
			copy = Sync.copy(),
		}
	end

	-- A remote hands the device its own copy of every table, never the server's.
	local function overTheWire(value: any): any
		if type(value) ~= "table" then
			return value
		end
		local out = {}
		for key, entry in value do
			out[key] = overTheWire(entry)
		end
		return out
	end

	-- What the Inventory service does after each change: overflow moves into free room.
	local function settle(s: Session)
		if #s.data.overflow > 0 and Model.free(s.data) > 0 then
			Model.drain(s.data, s.newId)
		end
	end

	-- One Heartbeat: the service's message, if any, sent (and lost on the way, if `lose`).
	-- Returns the kind sent, the device's outcome and the message's body.
	local function frame(s: Session, lose: boolean?): (string?, string?, any)
		local kind, rev, body = Sync.nextMessage(s.sender, Model.snapshot(s.data, s.unlocked))
		if kind == nil or lose then
			return kind, nil, body
		end
		return kind, Sync.receive(s.copy, kind, rev, overTheWire(body)), body
	end

	local function expectInStep(s: Session)
		expect.deepEqual(s.copy.snapshot, Model.snapshot(s.data, s.unlocked))
	end

	local function grant(s: Session, key: string, count: number)
		local result = Model.grant(s.data, key, count, "loot", 0, s.newId)
		settle(s)
		return result
	end

	-- A mid-game player: the starter kit worn, `count` records in the bag, no
	-- materials (so the tests' ore drops start or top up stacks on purpose).
	local function midGame(count: number): Session
		local s = session()
		for _, key in { "Peacekeeper", "DrifterHat", "WorkShirt", "DenimTrousers", "RidingBoots" } do
			local result = Model.grant(s.data, key, 1, "starter", 0, s.newId)
			Model.equip(s.data, result.ids[1], ANY_LEVEL)
		end
		local keys = {}
		for key, def in Items do
			if not def.retired and not def.starter and def.kind ~= "Material" then
				table.insert(keys, key)
			end
		end
		table.sort(keys)
		assert(#keys >= count, `only {#keys} items to fill the bag with`)
		for i = 1, count do
			Model.grant(s.data, keys[i], 1, "loot", 0, s.newId)
		end
		frame(s)
		return s
	end

	t.test("join: the first message is the whole inventory", function()
		local s = midGame(10)
		expect.equal(s.copy.rev, 1)
		expectInStep(s)
		expect.equal(frame(s), nil) -- nothing changed: nothing sent
	end)

	t.test("a drop topping up a stack sends just its new count", function()
		local s = session()
		grant(s, "SilverOre", 5)
		frame(s)
		local id = s.data.bag[1]
		grant(s, "SilverOre", 3)
		local kind, rev, body = Sync.nextMessage(s.sender, Model.snapshot(s.data, s.unlocked))
		expect.equal(kind, "patch")
		expect.deepEqual(body, { items = { [id] = 8 } })
		expect.equal(Sync.receive(s.copy, kind, rev, overTheWire(body)), "changed")
		expectInStep(s)
	end)

	t.test("a drop starting a stack sends the record and the bag's new end", function()
		local s = session()
		grant(s, "SilverOre", 50)
		frame(s)
		grant(s, "SilverOre", 2) -- the first stack is full: a second one starts
		local kind, rev, body = Sync.nextMessage(s.sender, Model.snapshot(s.data, s.unlocked))
		local id = s.data.bag[2]
		expect.deepEqual(body, { items = { [id] = { key = "SilverOre", count = 2 } }, bag = { append = { id } } })
		Sync.receive(s.copy, kind, rev, overTheWire(body))
		expectInStep(s)
	end)

	t.test("overflow: a full bag, taking off a bag and room opening stay in step", function()
		local s = session()
		local bag = grant(s, "PossiblesBag", 1)
		Model.equip(s.data, bag.ids[1], ANY_LEVEL)
		frame(s)
		for _ = 1, Model.capacity(s.data) do
			grant(s, "DrifterHat", 1)
		end
		grant(s, "SilverOre", 20) -- no room: it waits in overflow
		frame(s)
		expect.equal(s.copy.snapshot.overflow, 20)
		expectInStep(s)

		Model.unequip(s.data, "Bag") -- six records spill to overflow, the bag comes off anyway
		settle(s)
		frame(s)
		expectInStep(s)

		local waiting = #s.data.overflow
		for _ = 1, waiting do -- room opens: each entry moves back in, oldest first
			Model.discard(s.data, s.data.bag[1])
			settle(s)
		end
		frame(s)
		expectInStep(s)
		expect.equal(#s.data.overflow, 0)
		expect.equal(s.copy.snapshot.overflow, 0)
	end)

	t.test("wearing gear: a swap sends only the bag place that changed", function()
		local s = midGame(12)
		local hat = grant(s, "BlackStetson", 1).ids[1]
		local duster = grant(s, "TrailDuster", 1).ids[1]
		frame(s)
		local at = table.find(s.data.bag, duster)
		local worn = s.data.equipped.Top
		Model.equip(s.data, duster, ANY_LEVEL) -- the Work Shirt takes the duster's place in the bag
		local kind, rev, body = Sync.nextMessage(s.sender, Model.snapshot(s.data, s.unlocked))
		expect.deepEqual(body.bag, { put = { at, worn } })
		expect.deepEqual(body.equipped, { Top = duster })
		Sync.receive(s.copy, kind, rev, overTheWire(body))
		expectInStep(s)

		Model.equip(s.data, hat, ANY_LEVEL) -- a cosmetic goes on as the look
		Model.unequip(s.data, "Top")
		frame(s)
		expectInStep(s)
	end)

	t.test("Vault moves, the pass and an expansion stay in step", function()
		local s = midGame(8)
		s.unlocked = true -- the pass bought mid-session
		frame(s)
		expectInStep(s)
		local id = s.data.bag[3]
		Model.setLocked(s.data, id, true)
		expect.truthy(Model.toVault(s.data, id, s.unlocked))
		frame(s)
		expectInStep(s)
		Model.expandVault(s.data)
		frame(s)
		expectInStep(s)
		s.unlocked = false -- refunded: items still come out
		expect.truthy(Model.fromVault(s.data, id))
		frame(s)
		expectInStep(s)
	end)

	t.test("rejoin: a new device and server session start from a whole snapshot", function()
		local first = midGame(15)
		grant(first, "SilverOre", 7)
		frame(first)
		local again = session(Model.copy(first.data), first.newId)
		local kind = frame(again)
		expect.equal(kind, "snapshot")
		expectInStep(again)
	end)

	t.test("a lost message: one ask for a whole snapshot, then back in step", function()
		local s = midGame(6)
		grant(s, "SilverOre", 1)
		frame(s, true) -- lost on the way
		grant(s, "CopperOre", 2)
		local _, outcome = frame(s)
		expect.equal(outcome, "gap")
		grant(s, "CopperOre", 2)
		_, outcome = frame(s)
		expect.equal(outcome, nil) -- already asked: no second ask
		Sync.restart(s.sender) -- the service answers the resync
		expect.truthy(Sync.sendsWholeNext(s.sender))
		local kind
		kind, outcome = frame(s)
		expect.equal(kind, "snapshot")
		expect.equal(outcome, "changed")
		expectInStep(s)
		grant(s, "CopperOre", 2)
		_, outcome = frame(s)
		expect.equal(outcome, "changed")
		expectInStep(s)
	end)

	t.test("an ask that went unanswered is made again at the next patch", function()
		local s = midGame(4)
		grant(s, "SilverOre", 1)
		frame(s, true)
		grant(s, "SilverOre", 1)
		local _, outcome = frame(s)
		expect.equal(outcome, "gap")
		Sync.gapUnanswered(s.copy) -- e.g. "not loaded"
		grant(s, "SilverOre", 1)
		_, outcome = frame(s)
		expect.equal(outcome, "gap")
	end)

	t.test("a patch that doesn't fit the copy asks for a whole snapshot", function()
		for _, misfit in { { items = { nope = 3 } }, { bag = { put = { 99, "nope" } } } } do
			local s = midGame(3)
			local before = s.copy.snapshot
			local outcome, reason = Sync.receive(s.copy, "patch", s.copy.rev + 1, misfit)
			expect.equal(outcome, "gap")
			expect.equal(type(reason), "string")
			expect.equal(s.copy.snapshot, before) -- the copy is untouched
			expect.equal(s.copy.rev, 1)
			Sync.restart(s.sender)
			frame(s)
			expectInStep(s)
		end
	end)

	t.test("a patch before any whole snapshot asks for one", function()
		local copy = Sync.copy()
		expect.equal(Sync.receive(copy, "patch", 2, { overflow = 1 }), "gap")
		expect.equal(copy.snapshot, nil)
	end)

	t.test("a reloaded server session counting from 1 again is still taken", function()
		local s = midGame(5)
		for i = 1, 4 do
			grant(s, "SilverOre", i)
			frame(s)
		end
		expect.equal(s.copy.rev, 5)
		s.sender = Sync.sender() -- the service made a new one for this player
		grant(s, "CopperOre", 3)
		local kind, outcome = frame(s)
		expect.equal(kind, "snapshot")
		expect.equal(outcome, "changed")
		grant(s, "CopperOre", 3)
		_, outcome = frame(s)
		expect.equal(outcome, "changed")
		expectInStep(s)
	end)

	t.test("junk messages change nothing", function()
		local copy = Sync.copy()
		expect.equal(Sync.receive(copy, "snapshot", "1", {}), nil)
		expect.equal(Sync.receive(copy, "snapshot", 1, nil), nil)
		expect.equal(Sync.receive(copy, "result", 1, {}), nil)
		expect.equal(copy.snapshot, nil)
	end)

	-- Random changes from every kind the service makes, with a few lost messages;
	-- after every frame the device must hold exactly the server's view.
	t.test("random play keeps the device in step", function()
		local keys = {}
		for key, def in Items do
			if not def.retired then
				table.insert(keys, key)
			end
		end
		table.sort(keys)
		local slotsWorn = {}
		for _, def in Items do
			if def.slot and not table.find(slotsWorn, def.slot) then
				table.insert(slotsWorn, def.slot)
			end
		end
		table.sort(slotsWorn)

		for _, seed in FUZZ_SEEDS do
			-- Park-Miller: whole numbers well inside a double, so every runner rolls alike.
			local state = seed
			local function roll(n: number): number
				state = state * 16807 % 2147483647
				return state % n + 1
			end
			local function pick(list: { any }): any
				return if #list > 0 then list[roll(#list)] else nil
			end
			local s = session()
			local held: { any } = {} -- records lifted out for a trade, to come back later
			local changes = {
				function()
					local key = pick(keys)
					grant(s, key, roll((Items[key].stack or 1) * 2))
				end,
				function()
					local key = pick(keys)
					grant(s, key, 1)
				end,
				function()
					local id = pick(s.data.bag)
					if id then
						Model.equip(s.data, id, roll(ANY_LEVEL))
					end
				end,
				function()
					Model.unequip(s.data, pick(slotsWorn), roll(2) == 1)
				end,
				function()
					local id = pick(s.data.bag)
					if id then
						Model.move(s.data, id, roll(#s.data.bag + 2) - 1)
					end
				end,
				function()
					Model.sort(s.data)
				end,
				function()
					local id = pick(s.data.bag)
					local record = id and s.data.items[id]
					if record then
						Model.discard(s.data, id, roll(record.count))
					end
				end,
				function()
					local ids = {}
					for id in s.data.items do
						table.insert(ids, id)
					end
					table.sort(ids)
					local id = pick(ids)
					if id then
						Model.setLocked(s.data, id, roll(2) == 1)
					end
				end,
				function()
					local id = pick(s.data.bag)
					if id then
						Model.toVault(s.data, id, s.unlocked)
					end
				end,
				function()
					local id = pick(s.data.vault)
					if id then
						Model.fromVault(s.data, id)
					end
				end,
				function()
					s.unlocked = not s.unlocked
				end,
				function()
					Model.expandVault(s.data)
				end,
				function()
					Model.useWorn(s.data, "Tool") -- the one slot the game uses up (World/Tools)
				end,
				function()
					local id = pick(s.data.bag)
					local record = id and Model.detach(s.data, id)
					if record then
						table.insert(held, record)
					end
				end,
				function()
					local record = table.remove(held)
					if record then
						Model.attach(s.data, record)
					end
				end,
			}
			-- A lost message goes unnoticed until the next one arrives out of turn.
			local behind = false
			local seen: { [string]: number } = {} -- every kind of update met, so the run isn't vacuous
			local function tally(name: string)
				seen[name] = (seen[name] or 0) + 1
			end
			for _ = 1, FUZZ_STEPS do
				for _ = 1, roll(3) do -- a frame may hold several changes
					pick(changes)()
					settle(s)
				end
				local lose = roll(40) == 1
				local kind, outcome, body = frame(s, lose)
				behind = behind or (kind ~= nil and lose)
				if kind == "patch" then
					for _, value in body.items or {} do
						tally(if type(value) == "number" then "count" elseif value == false then "gone" else "record")
					end
					for _, field in { "bag", "vault" } do
						for op in body[field] or {} do
							tally(op)
						end
					end
				end
				if outcome == "gap" then
					tally("gap")
					Sync.restart(s.sender) -- the service answers the device's resync
					frame(s)
					behind = false
				end
				if not behind then
					expectInStep(s)
				end
				expect.deepEqual(Model.check(s.data), {})
			end
			for _, name in { "count", "gone", "record", "append", "remove", "put", "set", "gap" } do
				expect.truthy((seen[name] or 0) > 0)
			end
		end
	end)

	-- The same patch as main sent it before T50: whole records and whole lists.
	local function asBeforeT50(patch: any, now: any): any
		local before = table.clone(patch)
		if patch.items then
			before.items = {}
			for id, value in patch.items do
				before.items[id] = if type(value) == "number" then now.items[id] else value
			end
		end
		for _, field in { "bag", "vault" } do
			if patch[field] and patch[field].put then
				before[field] = { set = now[field] }
			end
		end
		return before
	end

	t.test("sizes: a drop costs a few dozen bytes, not the whole bag", function()
		local s = midGame(25)
		local rows = {}
		local function measure(label: string, change: () -> ())
			change()
			settle(s)
			local now = Model.snapshot(s.data, s.unlocked)
			local kind, rev, body = Sync.nextMessage(s.sender, now)
			assert(kind == "patch" and body, label .. ": expected a patch")
			Sync.receive(s.copy, kind, rev, overTheWire(body))
			expectInStep(s)
			local row = {
				label = label,
				whole = WireSize.of("snapshot", rev, now),
				before = WireSize.of(kind, rev, asBeforeT50(body, now)),
				after = WireSize.of(kind, rev, body),
			}
			table.insert(rows, row)
			expect.truthy(row.after <= row.before)
			return row
		end

		grant(s, "SilverOre", 10)
		frame(s)
		local topUp = measure("drop: a stack topped up", function()
			grant(s, "SilverOre", 4)
		end)
		local newStack = measure("drop: a new stack", function()
			grant(s, "CopperOre", 4)
		end)
		measure("boss drop: three items", function()
			grant(s, "SilverOre", 3)
			grant(s, "CopperOre", 2)
			grant(s, "TrailDuster", 1)
		end)
		local duster = s.data.bag[#s.data.bag]
		local swap = measure("gear swap", function()
			Model.equip(s.data, duster, ANY_LEVEL)
		end)
		for _ = 1, Model.free(s.data) do
			grant(s, "DrifterHat", 1)
		end
		frame(s)
		measure("drop: bag full, into overflow", function()
			grant(s, "GoldOre", 2)
		end)

		print(string.format("%-32s %8s %8s %8s", "bytes on the wire", "whole", "before", "after"))
		for _, row in rows do
			print(string.format("%-32s %8d %8d %8d", row.label, row.whole, row.before, row.after))
		end

		expect.truthy(topUp.after < topUp.before)
		expect.truthy(topUp.after <= TOP_UP_BYTES_MOST)
		expect.truthy(newStack.after <= NEW_STACK_BYTES_MOST)
		expect.truthy(swap.after <= GEAR_SWAP_BYTES_MOST)
		expect.truthy(swap.after * 5 < swap.before)
		expect.truthy(topUp.after * 30 < topUp.whole)
	end)
end
