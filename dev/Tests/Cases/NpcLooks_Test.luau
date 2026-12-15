-- Tests for the creature renderers' tracker (Shared.Util NpcLooks) under
-- streaming: a look is built whenever a model's root arrives, however late,
-- dropped when the root streams out, and built again on the new root that
-- streams back in. Stand-in models and signals, so it runs under Lune and in
-- Studio alike.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local NpcLooks = require(ReplicatedStorage.Shared.Util.NpcLooks)
	local expect = t.expect

	local function signal()
		local handlers = {}
		local event = {}
		function event:Connect(handler)
			local entry = { handler = handler, live = true }
			table.insert(handlers, entry)
			return {
				Disconnect = function()
					entry.live = false
				end,
			}
		end
		function event.fire(...)
			for _, entry in handlers do
				if entry.live then
					entry.handler(...)
				end
			end
		end
		return event
	end

	local function part(name: string)
		return {
			Name = name,
			IsA = function(_, class)
				return class == "BasePart"
			end,
		}
	end

	-- A creature model as a device sees it: children come and go as they stream.
	local function model(children: { any }?)
		local held = children or {}
		local fake = { ChildAdded = signal(), ChildRemoved = signal() }
		function fake:IsA(class)
			return class == "Model"
		end
		function fake:FindFirstChild(name)
			for _, child in held do
				if child.Name == name then
					return child
				end
			end
			return nil
		end
		function fake.streamIn(child)
			table.insert(held, child)
			fake.ChildAdded.fire(child)
		end
		function fake.streamOut(child)
			table.remove(held, assert(table.find(held, child)))
			fake.ChildRemoved.fire(child)
		end
		return fake
	end

	-- A Look stand-in that records what was built and destroyed.
	local function recorder()
		local log = { built = {}, destroyed = {}, forgotten = 0 }
		local drawer = {
			new = function(drawn, root)
				local look = { model = drawn, root = root }
				table.insert(log.built, look)
				return look
			end,
			destroy = function(look)
				table.insert(log.destroyed, look)
			end,
		}
		local tracker = NpcLooks.new("Test", drawer, function()
			log.forgotten += 1
		end)
		return tracker, log
	end

	t.test("a model that arrives with its root is drawn at once", function()
		local tracker, log = recorder()
		local root = part("HumanoidRootPart")
		local creature = model({ root })
		NpcLooks.track(tracker, creature :: any)
		expect.equal(#log.built, 1)
		expect.equal(tracker.looks[creature].root, root)
	end)

	t.test("a model that arrives without its root is drawn when it streams in, however late", function()
		local tracker, log = recorder()
		local creature = model()
		NpcLooks.track(tracker, creature :: any)
		expect.equal(#log.built, 0)
		creature.streamIn(part("Hitbox"))
		expect.equal(#log.built, 0)
		local root = part("HumanoidRootPart")
		creature.streamIn(root)
		expect.equal(#log.built, 1)
		expect.equal(tracker.looks[creature].root, root)
	end)

	t.test("its root streaming out drops the look; the new root streaming back in draws it again", function()
		local tracker, log = recorder()
		local first = part("HumanoidRootPart")
		local creature = model({ first })
		NpcLooks.track(tracker, creature :: any)
		NpcLooks.gate(tracker, creature :: any)
		creature.streamOut(first)
		expect.equal(tracker.looks[creature], nil)
		expect.equal(tracker.gates[creature], nil)
		expect.equal(#log.destroyed, 1)
		expect.equal(log.forgotten, 1)
		local second = part("HumanoidRootPart")
		creature.streamIn(second)
		expect.equal(#log.built, 2)
		expect.equal(tracker.looks[creature].root, second)
	end)

	t.test("another part streaming out keeps the look", function()
		local tracker, log = recorder()
		local hitbox = part("Hitbox")
		local creature = model({ part("HumanoidRootPart"), hitbox })
		NpcLooks.track(tracker, creature :: any)
		creature.streamOut(hitbox)
		expect.truthy(tracker.looks[creature])
		expect.equal(#log.destroyed, 0)
	end)

	t.test("a model tracked twice is drawn once", function()
		local tracker, log = recorder()
		local creature = model()
		NpcLooks.track(tracker, creature :: any)
		NpcLooks.track(tracker, creature :: any)
		creature.streamIn(part("HumanoidRootPart"))
		expect.equal(#log.built, 1)
	end)

	t.test("only models are tracked", function()
		local tracker, log = recorder()
		local notModel = part("HumanoidRootPart")
		NpcLooks.track(tracker, notModel :: any)
		expect.equal(next(tracker.watches), nil)
		expect.equal(#log.built, 0)
	end)

	t.test("untracked, it is forgotten and a later root draws nothing", function()
		local tracker, log = recorder()
		local creature = model({ part("HumanoidRootPart") })
		NpcLooks.track(tracker, creature :: any)
		NpcLooks.untrack(tracker, creature :: any)
		expect.equal(tracker.looks[creature], nil)
		expect.equal(tracker.watches[creature], nil)
		expect.equal(#log.destroyed, 1)
		creature.streamIn(part("HumanoidRootPart"))
		expect.equal(#log.built, 1)
	end)

	t.test("forgotten by its renderer (its look threw), it waits for a new root", function()
		local tracker, log = recorder()
		local first = part("HumanoidRootPart")
		local creature = model({ first })
		NpcLooks.track(tracker, creature :: any)
		NpcLooks.forget(tracker, creature :: any)
		expect.equal(tracker.looks[creature], nil)
		creature.streamOut(first)
		expect.equal(#log.destroyed, 1)
		creature.streamIn(part("HumanoidRootPart"))
		expect.equal(#log.built, 2)
	end)

	t.test("rebuild swaps the look on the same root", function()
		local tracker, log = recorder()
		local root = part("HumanoidRootPart")
		local creature = model({ root })
		NpcLooks.track(tracker, creature :: any)
		local old = tracker.looks[creature]
		local fresh = NpcLooks.rebuild(tracker, creature :: any, root :: any)
		expect.equal(tracker.looks[creature], fresh)
		expect.equal(log.destroyed[1], old)
		creature.streamOut(root)
		expect.equal(tracker.looks[creature], nil)
		expect.equal(log.destroyed[2], fresh)
	end)
end
