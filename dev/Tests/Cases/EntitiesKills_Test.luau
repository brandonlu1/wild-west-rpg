-- Tests for Server.Services.Core.Entities kill credit: who gets a kill,
-- when credit starts over, and which deaths never pay (practice targets,
-- a boss's first half, kills no player helped with).
-- Tables stand in for players: Entities only keys on them and reads Parent.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local Entities = require(ServerScriptService.Server.Services.Core.Entities)
	local expect = t.expect

	local SPOT = Vector3.new(12, 3, -40)
	local alice = { Name = "Alice", Parent = game } -- a player still in the game has a Parent
	local bob = { Name = "Bob", Parent = game }

	local function body(): Model
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Position = SPOT
		root.Parent = model
		model.PrimaryPart = root
		return model
	end

	-- A record and the kills heard for it (filled in place), by its unique name.
	local function creature(info): (any, { any }, () -> ())
		local model = body()
		info.maxHealth = info.maxHealth or 100
		local record = Entities.add(model, info)
		local kills = {}
		local stop = Entities.onKilled(function(kill)
			if kill.name == info.name then
				table.insert(kills, kill)
			end
		end)
		local function cleanup()
			stop()
			Entities.remove(record)
			model:Destroy()
		end
		return record, kills, cleanup
	end

	local function hit(record, by, amount)
		record.lastHitBy = by -- as DamageChain does before each hit
		return Entities.damage(record, amount)
	end

	local function names(players): string
		local list = {}
		for _, player in players do
			table.insert(list, player.Name)
		end
		table.sort(list)
		return table.concat(list, ",")
	end

	t.test("everyone who hurt it is credited, with its level, rank and tier", function()
		local record, kills, cleanup = creature({ type = "Coyote", name = "Credit Coyote", level = 4 })
		hit(record, alice, 40)
		hit(record, nil, 10) -- an NPC's shot credits nobody
		hit(record, bob, 60)
		expect.equal(#kills, 1)
		local kill = kills[1]
		expect.equal(names(kill.killers), "Alice,Bob")
		expect.equal(kill.type, "Coyote")
		expect.equal(kill.level, 4)
		expect.equal(kill.rank, "mob")
		expect.equal(kill.reward, "grind")
		expect.equal(kill.position, SPOT)
		cleanup()
	end)

	t.test("healing to full starts credit over", function()
		local record, kills, cleanup = creature({ type = "Coyote", name = "Calm Coyote" })
		hit(record, alice, 50)
		Entities.restore(record)
		hit(record, bob, 100)
		expect.equal(names(kills[1].killers), "Bob")
		cleanup()
	end)

	t.test("players who left are not credited; nobody left means no kill", function()
		local gone = { Name = "Gone", Parent = nil }
		local record, kills, cleanup = creature({ type = "Coyote", name = "Lonely Coyote" })
		hit(record, gone, 100)
		expect.equal(#kills, 0)
		cleanup()
	end)

	t.test("a departed player's lingering hits earn no share", function()
		local gone = { Name = "Gone", Parent = nil }
		local record, _kills, cleanup = creature({ type = "Coyote", name = "Ticking Coyote" })
		hit(record, gone, 30) -- a burn they left behind still ticking
		expect.equal(record.hurtBy[gone], nil)
		hit(record, alice, 10)
		expect.equal(record.hurtBy[alice], 10)
		cleanup()
	end)

	t.test("practice targets and NPC-only kills never pay", function()
		local dummy, dummyKills, cleanDummy = creature({ type = "StrawBandit", name = "Test Straw" })
		hit(dummy, alice, 100)
		expect.equal(#dummyKills, 0)
		cleanDummy()

		local npcKill, npcKills, cleanNpc = creature({ type = "Coyote", name = "Feud Coyote" })
		hit(npcKill, nil, 100)
		expect.equal(#npcKills, 0)
		cleanNpc()
	end)

	t.test("a boss's first half isn't the kill; its last is, once, shared with the first half's fighters", function()
		local phase = 1
		local record, kills, cleanup = creature({
			type = "Judge",
			name = "Test Judge",
			finalDeath = function()
				return phase == 2
			end,
		})
		hit(record, alice, 100) -- Alice fights only the first half
		expect.equal(#kills, 0)
		phase = 2
		Entities.restore(record, true)
		hit(record, bob, 60)
		hit(record, bob, 60)
		hit(record, bob, 60) -- already down: no second kill
		expect.equal(#kills, 1)
		expect.equal(names(kills[1].killers), "Alice,Bob")
		expect.equal(kills[1].reward, "boss")
		cleanup()
	end)

	t.test("healing while hidden starts credit over and leaves it out of reach", function()
		local record, kills, cleanup = creature({ type = "DesertTarantula", name = "Test Tarantula" })
		hit(record, alice, 30)
		record.alive = false -- in its burrow, as Tarantulas does
		Entities.heal(record)
		expect.equal(record.health, record.maxHealth)
		expect.falsy(record.alive)
		expect.equal(hit(record, bob, 30), record.maxHealth) -- can't be hurt while hidden
		record.alive = true
		hit(record, bob, 100)
		expect.equal(names(kills[1].killers), "Bob")
		cleanup()
	end)

	t.test("name, level and rank come from the NpcTypes row unless given", function()
		local record, _, cleanup = creature({ type = "Wolf", name = "Row Wolf" })
		expect.equal(record.level, 10)
		expect.equal(record.rank, "mob")
		expect.equal(record.reward, "grind")
		cleanup()
		local plain = body()
		local fromRow = Entities.add(plain, { type = "DireWolf", maxHealth = 50 })
		expect.equal(fromRow.name, "Dire Wolf")
		expect.equal(fromRow.reward, "miniboss")
		Entities.remove(fromRow)
		plain:Destroy()
	end)

	t.test("an unknown type is refused loudly", function()
		local model = body()
		expect.throws(function()
			Entities.add(model, { name = "x", type = "NoSuchCreature", level = 1, maxHealth = 1 })
		end)
		model:Destroy()
	end)

	t.test("a stopped listener hears nothing", function()
		local heard = 0
		local stop = Entities.onKilled(function(kill)
			if kill.name == "Quiet Coyote" then
				heard += 1
			end
		end)
		stop()
		local record, _, cleanup = creature({ type = "Coyote", name = "Quiet Coyote" })
		hit(record, alice, 100)
		expect.equal(heard, 0)
		cleanup()
	end)

	-- Damage shares (the Loot service's) ---------------------------------------

	t.test("a kill reports what each killer dealt, an overkill only what was left", function()
		local record, kills, cleanup = creature({ type = "Coyote", name = "Share Coyote" })
		hit(record, alice, 40)
		Entities.heal(record) -- a full heal starts the fight, and the shares, over
		hit(record, alice, 30)
		hit(record, bob, 500)
		hit(record, bob, 50) -- dead already: no second kill
		task.wait()
		expect.equal(#kills, 1)
		expect.equal(kills[1].damage[alice], 30)
		expect.equal(kills[1].damage[bob], 70)
		expect.equal(kills[1].fightHealth, 100)
		cleanup()
	end)

	t.test("a fight in two phases measures shares against both pools", function()
		local record, kills, cleanup = creature({ type = "Judge", name = "Share Judge", maxHealth = 300 })
		hit(record, alice, 100)
		record.maxHealth = 500 -- the second half, as the Judge sets it
		Entities.restore(record, true)
		Entities.setMaxHealth(record, 600) -- and a boss that grows with the group
		hit(record, alice, 600)
		task.wait()
		expect.equal(#kills, 1)
		expect.equal(kills[1].fightHealth, 300 + 600)
		expect.equal(kills[1].damage[alice], 700)
		cleanup()
	end)
end
