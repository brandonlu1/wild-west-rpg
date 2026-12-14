--[[
	CreatureScenarios: the scripted fights creature_traces runs. Each one
	boots `services` on a fresh FakeWorld, then `run(world, registry, load)`
	walks players about and hurts, stuns and kills creatures on a timeline
	(seconds from the start), stepping the world to `length`.

	Positions are offsets (x, z) from a home's centre on the map. Each
	scenario covers what its creatures do: notice, chase, attack, group up,
	flee, give up past the leash, heal when calm, get stunned, go down and
	come back, and a player leaving mid-fight.
]]
local roblox = require("@lune/roblox")

local Vector3 = roblox.Vector3

local HITBOXES = "Hitboxes" -- Entities' folder of hitbox parts in the Workspace

type Step = { number } -- { seconds, x, z } from the home's centre

local function helpers(world, registry, load)
	local HomeGround = load("./src/ReplicatedStorage/Shared/Util/HomeGround")
	local h = {}

	function h.centre(home: string): Vector3
		return HomeGround.centre(home)
	end

	-- A player walking `steps` round `centre`.
	function h.player(name: string, centre: Vector3, steps: { Step })
		local path = {}
		for _, step in steps do
			table.insert(path, { step[1], centre + Vector3.new(step[2], 0, step[3]) })
		end
		return world.addPlayer(name, path)
	end

	local function model(name: string)
		return world.named(name, "Model") or error("CreatureScenarios: no model named " .. name, 3)
	end

	local function recordOf(name: string)
		local id = model(name):GetAttribute("EntityId")
		for _, part in world.Workspace:FindFirstChild(HITBOXES):GetChildren() do
			if part:GetAttribute("EntityId") == id then
				return (registry.Entities.fromHitbox(part))
			end
		end
		error("CreatureScenarios: " .. name .. " has no Entities record", 3)
	end

	-- A hit as DamageChain lands it: health down, onHit, then onDeath at none.
	function h.hit(at: number, name: string, amount: number, zone: string?)
		world.at(at, function()
			local record = recordOf(name)
			if not record.alive or not record.hitboxes[1].CanQuery then
				world.event(`test misses {name}: not targetable`)
				return
			end
			world.event(`test hits {name} for {amount}`)
			local health = registry.Entities.damage(record, amount)
			if record.onHit then
				world.globals.task.spawn(record.onHit, record, zone or "Body", amount, nil)
			end
			if health <= 0 and record.onDeath then
				world.globals.task.spawn(record.onDeath, record)
			end
		end)
	end

	function h.kill(at: number, name: string)
		world.at(at, function()
			local record = recordOf(name)
			h.hit(world.elapsed(), name, record.health)
		end)
	end

	-- As StatusEffects marks a stun on a creature's model.
	function h.stun(at: number, name: string, seconds: number)
		world.at(at, function()
			model(name):SetAttribute("Stunned", true)
		end)
		world.at(at + seconds, function()
			model(name):SetAttribute("Stunned", nil)
		end)
	end

	function h.slow(at: number, name: string, seconds: number, keep: number)
		world.at(at, function()
			model(name):SetAttribute("SpeedScale", keep)
		end)
		world.at(at + seconds, function()
			model(name):SetAttribute("SpeedScale", nil)
		end)
	end

	-- A player's dash (Shared/Movement stamps DashStart on the character).
	function h.dash(at: number, player)
		world.at(at, function()
			player.Character:SetAttribute("DashStart", world.now)
		end)
	end

	function h.leave(at: number, player)
		world.at(at, function()
			world.event(`test {player.Name} leaves`)
			world.removePlayer(player)
		end)
	end

	return h
end

local function scenario(name: string, services: { string }, length: number, script)
	return {
		name = name,
		services = services,
		run = function(world, registry, load)
			script(helpers(world, registry, load), world, registry)
			world.runUntil(length)
		end,
	}
end

return {
	-- Coyotes circle and dart in one at a time; a hurt one flees; past the
	-- leash they give up, and calm again they heal.
	scenario("canines_coyotes", { "Canines" }, 70, function(h)
		local den = h.centre("Coyotes")
		h.player("Ann", den, {
			{ 0, 90, 0 },
			{ 3, 90, 0 },
			{ 9, 6, 4 },
			{ 14, 0, -6 },
			{ 20, -8, 2 },
			{ 24, 4, 8 },
			{ 30, 120, 10 }, -- runs off past the leash
			{ 48, 120, 10 },
			{ 54, 10, 0 }, -- back for more
			{ 70, 0, 0 },
		})
		h.hit(13, "Coyote 1", 70) -- under FLEE_AT: it runs
		h.stun(16, "Coyote 2", 1.5)
		h.slow(18, "Coyote 3", 4, 0.5)
		h.kill(21, "Coyote 4")
		h.hit(25, "Coyote 2", 20)
	end),

	-- Wolves hold off, dart in for bites, lunge when you run, latch on, and
	-- let go when you dash; a second player joins and the first leaves.
	scenario("canines_wolves", { "Canines" }, 60, function(h)
		local den = h.centre("Wolves")
		local bo = h.player("Bo", den, {
			{ 0, 100, 0 },
			{ 2, 100, 0 },
			{ 8, 10, 0 },
			{ 12, 0, 0 },
			{ 14, -16, 10 }, -- runs: lunge range
			{ 17, -30, 20 },
			{ 20, -10, 6 },
			{ 26, 14, -12 },
			{ 30, 0, 0 },
			{ 60, 0, 0 },
		})
		h.player("Cy", den, {
			{ 0, -100, 40 },
			{ 18, -100, 40 },
			{ 24, -12, 8 },
			{ 40, 6, -6 },
			{ 60, 140, 0 },
		})
		h.dash(15.5, bo)
		h.dash(19, bo)
		h.dash(23, bo)
		h.stun(27, "Wolf 1", 1)
		h.leave(36, bo)
		h.kill(38, "Wolf 2")
	end),

	-- The Dire Wolf howls and rallies; killed, it comes back after its respawn.
	scenario("canines_direwolf", { "Canines" }, 70, function(h)
		local den = h.centre("DireWolf")
		h.player("Dee", den, {
			{ 0, 80, 0 },
			{ 4, 12, 0 },
			{ 10, -6, 6 },
			{ 18, 8, -10 },
			{ 26, 0, 0 },
			{ 70, 0, 0 },
		})
		h.slow(12, "Dire Wolf", 3, 0.4)
		h.kill(30, "Dire Wolf")
	end),

	-- The mother throws boulders and the brood stings and flips; boulders
	-- regrow; brood die and come back.
	scenario("scorpions", { "Scorpions" }, 70, function(h)
		local den = h.centre("Scorpions")
		h.player("Eve", den, {
			{ 0, 110, 0 },
			{ 3, 110, 0 },
			{ 10, 30, 10 },
			{ 18, 12, -4 },
			{ 26, -10, 16 },
			{ 32, 0, 0 },
			{ 40, 130, 0 }, -- leaves past the leash
			{ 52, 130, 0 },
			{ 58, 20, 0 },
			{ 70, 20, 0 },
		})
		h.stun(20, "Scorpion 1", 1.2)
		h.kill(24, "Scorpion 2")
		h.hit(28, "Mother Scorpion", 200)
	end),

	-- Rattlesnakes rest, bite, lunge and spit; the boss's brood is summoned
	-- and dismissed; a summoned one killed stays dead.
	scenario("snakes", { "Snakes" }, 70, function(h, world, registry)
		local pit = h.centre("Snakes")
		h.player("Fay", pit, {
			{ 0, 90, 0 },
			{ 3, 90, 0 },
			{ 10, 8, 4 },
			{ 18, -6, -4 },
			{ 24, 20, 20 },
			{ 30, 0, 0 },
			{ 38, 120, 0 }, -- past the leash
			{ 50, 120, 0 },
			{ 56, 4, 0 },
			{ 70, 4, 0 },
		})
		local brood = {}
		world.at(12, function()
			brood[1] = registry.Snakes.summon(pit + Vector3.new(6, 0, 6), pit, 20)
			brood[2] = registry.Snakes.summon(pit + Vector3.new(-6, 0, 6), pit, 20)
			world.event(`test summoned {brood[1] and brood[1].Name} {brood[2] and brood[2].Name}`)
		end)
		world.at(20, function()
			brood[1].Name = "Brood One" -- (a unique name to aim the kill at)
		end)
		h.kill(21, "Brood One")
		world.at(26, function()
			world.event(`test brood alive {registry.Snakes.alive(brood[1])} {registry.Snakes.alive(brood[2])}`)
			registry.Snakes.dismiss(brood[2])
			world.event(`test brood alive after dismiss {registry.Snakes.alive(brood[2])}`)
		end)
		h.stun(15, "Rattlesnake 1", 1)
		h.kill(28, "Rattlesnake 2")
	end),

	-- The tarantula lurks in its holes, burst out, scuttle, cling and get
	-- thrown off by a dash, run home and dive, and come back up.
	scenario("tarantulas", { "Tarantulas" }, 70, function(h)
		local nest = h.centre("Tarantulas")
		local gil = h.player("Gil", nest, {
			{ 0, 90, 0 },
			{ 3, 90, 0 },
			{ 10, 10, 0 },
			{ 16, 0, 6 },
			{ 22, -10, -4 },
			{ 28, 6, -8 },
			{ 34, 110, 0 }, -- past the leash
			{ 48, 110, 0 },
			{ 54, 0, 0 },
			{ 70, 0, 0 },
		})
		for second = 12, 30, 1.5 do -- shots all through the fight (it can't be hit while hidden)
			h.hit(second, "Desert Tarantula", 30)
		end
		h.dash(17, gil)
		h.dash(24, gil)
		h.stun(20, "Desert Tarantula", 1)
		h.kill(31, "Desert Tarantula")
		h.hit(40, "Desert Tarantula", 30) -- down or hidden: misses
	end),
}
