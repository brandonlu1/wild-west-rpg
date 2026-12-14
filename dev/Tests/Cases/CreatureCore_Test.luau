-- Tests for the shared creature system's own rules (Server Npc and Groups):
-- Groups' attack turns, Navigation's wander spot and facing, Perception's
-- calm healing, Brain's minds, and NpcDirector's life of a creature. How the
-- creatures behave on them is pinned by tools/tests/creature_traces.
-- Studio runs cases inside a live server whose creatures use these same
-- modules, so the cases that wire Perception, Brain and NpcDirector to
-- stand-ins are registered under Lune only.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local Services = ServerScriptService.Server.Services
	local Brain = require(Services.Npc.Brain)
	local Groups = require(Services.Groups.Groups)
	local Navigation = require(Services.Npc.Navigation)
	local NpcDirector = require(Services.Npc.NpcDirector)
	local Perception = require(Services.Npc.Perception)
	local expect = t.expect
	local underLune = typeof(game:GetService("Players")) == "table"

	-- A Random stand-in that hands out scripted numbers.
	local function scriptedRng(values: { number })
		local index = 0
		return {
			NextNumber = function(_, low: number?, high: number?)
				index += 1
				local share = values[index]
				return (low or 0) + share * ((high or 1) - (low or 0))
			end,
		} :: any
	end

	local function body(position: Vector3, look: Vector3)
		local root = Instance.new("Part")
		root.CFrame = CFrame.lookAt(position, position + look)
		return root
	end

	t.test("Groups: another member busy is its turn; itself and the knocked out don't count", function()
		local pack = Groups.pack()
		local a = { state = "roam", busy = false }
		local b = { state = "roam", busy = false }
		local c = { state = "down", busy = true }
		Groups.join(pack, a)
		Groups.join(pack, b)
		Groups.join(pack, c)
		local function busy(other)
			return other.busy
		end
		expect.equal(Groups.othersBusy(pack, a, busy), false) -- c is down
		a.busy = true
		expect.equal(Groups.othersBusy(pack, a, busy), false) -- only itself
		expect.equal(Groups.othersBusy(pack, b, busy), true)
		a.state = "gone"
		expect.equal(Groups.othersBusy(pack, b, busy), false)
	end)

	t.test("Navigation.lined: 1 facing the way it goes, -1 facing away, nil standing still", function()
		local npc = { root = body(Vector3.zero, Vector3.new(0, 0, -1)) } :: any
		expect.near(Navigation.lined(npc, Vector3.new(0, 0, -5)) :: number, 1, 1e-6)
		expect.near(Navigation.lined(npc, Vector3.new(0, 0, 5)) :: number, -1, 1e-6)
		expect.near(Navigation.lined(npc, Vector3.new(3, 0, 0)) :: number, 0, 1e-6)
		expect.equal(Navigation.lined(npc, Vector3.zero), nil)
	end)

	t.test("Navigation.wanderGoal keeps its spot until it arrives, then picks one in the circle", function()
		local npc = {
			root = { Position = Vector3.new(0, 3, 0) }, -- (Lune's Part has no Position to read)
			home = { centre = Vector3.new(100, 0, 100) },
			goal = nil,
		} :: any
		-- angle share 0 (along +x), reach share 1 (the circle's edge)
		local first = Navigation.wanderGoal(npc, 10, 2, scriptedRng({ 0, 1 }))
		expect.near(first.X, 110, 1e-6)
		expect.near(first.Z, 100, 1e-6)
		expect.equal(npc.goal, first)
		expect.equal(Navigation.wanderGoal(npc, 10, 2, scriptedRng({})), first) -- far off: the same spot
		npc.root.Position = Vector3.new(109, 3, 100)
		local second = Navigation.wanderGoal(npc, 10, 2, scriptedRng({ 0.5, 0 })) -- arrived: centre (reach 0)
		expect.near(second.X, 100, 1e-6)
		expect.near(second.Z, 100, 1e-6)
	end)

	if not underLune then
		return
	end

	t.test("Perception.healIfCalm heals a hurt creature only after calmFor seconds without a fight", function()
		local healed = 0
		Perception.init({
			Entities = {
				heal = function(record)
					healed += 1
					record.health = record.maxHealth
				end,
			},
		})
		local npc = { calmSince = 100, record = { health = 40, maxHealth = 90 } } :: any
		Perception.healIfCalm(npc, 107, 8)
		expect.equal(healed, 0)
		Perception.healIfCalm(npc, 108.5, 8)
		expect.equal(healed, 1)
		expect.equal(npc.record.health, 90)
		Perception.healIfCalm(npc, 120, 8) -- full already
		expect.equal(healed, 1)
	end)

	t.test("Brain: a mind is named once; a body joins only the mind its NpcTypes row names", function()
		local mind = Brain.define("canine", { think = function() end, frame = function() end, interrupt = function() end })
		expect.equal(pcall(Brain.define, "canine", mind.definition), false)
		local npc = { state = "roam" } :: any
		expect.equal(pcall(Brain.add, mind, npc, "Scorpion"), false) -- a scorpion's brain
		Brain.add(mind, npc, "Coyote")
		expect.equal(pcall(Brain.add, mind, npc, "Coyote"), false) -- in already
		expect.equal(#mind.bodies, 1)
		local before = mind.bodies
		Brain.remove(mind, npc)
		expect.equal(#mind.bodies, 0)
		expect.equal(#before, 1) -- a frame walking the old list finishes it
		local first = Brain.firstThink("Coyote", 50, scriptedRng({ 1 }))
		expect.near(first, 50 + 1 / 8, 1e-9) -- within the first think (NpcTypes thinkRate 8)
	end)

	-- NpcDirector over stand-ins: Entities records the calls, Brain the bodies.
	local function director()
		local calls = {}
		local deaths = {}
		NpcDirector.init({
			Entities = {
				add = function(_model, info)
					local record = { health = info.maxHealth, maxHealth = info.maxHealth }
					deaths[record] = info.onDeath
					return record
				end,
				setTargetable = function(_record, on)
					table.insert(calls, if on then "targetable" else "untargetable")
				end,
				restore = function()
					table.insert(calls, "restore")
				end,
				remove = function()
					table.insert(calls, "remove")
				end,
			},
			Brain = {
				add = function()
					table.insert(calls, "brain add")
				end,
				remove = function()
					table.insert(calls, "brain remove")
				end,
			},
		})
		return calls, deaths
	end

	-- A life whose hooks record their calls and set the states the real ones do.
	local function life(calls, npc, overrides: { [string]: any }?)
		local spec = {
			mind = {},
			type = "Coyote",
			maxHealth = 90,
			tag = "CreatureCoreTest",
			downFor = 0,
			respawnAfter = 0,
			knockedOut = function()
				npc.state = "down"
				table.insert(calls, "knockedOut")
			end,
			vanished = function()
				npc.state = "gone"
				table.insert(calls, "vanished")
			end,
			place = function()
				table.insert(calls, "place")
			end,
			revived = function()
				npc.state = "roam"
				table.insert(calls, "revived")
			end,
			removed = function()
				table.insert(calls, "removed")
			end,
		}
		for key, value in overrides or {} do
			spec[key] = value
		end
		return spec
	end

	local function waitFor(done: () -> boolean)
		for _ = 1, 50 do
			if done() then
				return
			end
			task.wait()
		end
		error("timed out")
	end

	t.test("NpcDirector: knocked out, gone, placed and back, in that order", function()
		local calls, deaths = director()
		local npc = { model = Instance.new("Model"), state = "roam" } :: any
		local record = NpcDirector.spawn(npc, life(calls, npc))
		expect.equal(npc.record, record)
		expect.equal(table.concat(calls, ", "), "brain add")
		table.clear(calls)
		task.spawn(deaths[record], record)
		waitFor(function()
			return calls[#calls] == "revived"
		end)
		expect.equal(table.concat(calls, ", "), "knockedOut, untargetable, vanished, place, restore, targetable, revived")
		NpcDirector.remove(npc)
	end)

	t.test("NpcDirector: no respawn means removed for good; removed mid-life it stops", function()
		local calls, deaths = director()
		local brood = { model = Instance.new("Model"), state = "roam" } :: any
		local broodLife = life(calls, brood)
		broodLife.respawnAfter = nil
		local record = NpcDirector.spawn(brood, broodLife)
		table.clear(calls)
		task.spawn(deaths[record], record)
		waitFor(function()
			return calls[#calls] == "removed"
		end)
		expect.equal(table.concat(calls, ", "), "knockedOut, untargetable, vanished, brain remove, remove, removed")
		table.clear(calls)
		NpcDirector.remove(brood) -- gone already: nothing more happens
		expect.equal(#calls, 0)

		local dismissed = { model = Instance.new("Model"), state = "roam" } :: any
		record = NpcDirector.spawn(dismissed, life(calls, dismissed, { downFor = 0.05 }))
		table.clear(calls)
		task.spawn(deaths[record], record)
		NpcDirector.remove(dismissed) -- while it lies knocked out
		task.wait(0.1)
		expect.equal(table.concat(calls, ", "), "knockedOut, untargetable, brain remove, remove, removed")
	end)

	t.test("NpcDirector: a knockedOut hook that leaves the creature in play fails loudly", function()
		local calls, deaths = director()
		local npc = { model = Instance.new("Model"), state = "roam" } :: any
		local record = NpcDirector.spawn(npc, life(calls, npc, { knockedOut = function() end }))
		local ok, problem = pcall(deaths[record], record)
		expect.equal(ok, false)
		expect.truthy(string.find(tostring(problem), "not out of play", 1, true))
		NpcDirector.remove(npc)
	end)
end
