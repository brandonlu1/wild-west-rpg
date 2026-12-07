-- Tests for ReplicatedStorage.Shared.Progression.SteadyAim (the Body tree's
-- Steady Aim augment: held still while aiming, the spread closes to a pin) and
-- Shared.Progression.Augments (the Player attribute listing slotted augments,
-- read through the real SkillRules and SkillTrees).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Augments = require(ReplicatedStorage.Shared.Progression.Augments)
	local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
	local LongGun = require(ReplicatedStorage.Shared.Movement.LongGun)
	local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
	local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
	local SteadyAim = require(ReplicatedStorage.Shared.Progression.SteadyAim)
	local expect = t.expect

	-- A stand-in Player: only GetAttribute is read.
	local function playerWith(augments: any): any
		return {
			GetAttribute = function(_, name)
				return if name == Augments.ATTRIBUTE then augments else nil
			end,
		}
	end

	t.test("Steady Aim is the Body tree's augment the page names", function()
		local node = SkillTrees.nodes[SteadyAim.ID]
		expect.truthy(node)
		expect.equal(node.kind, "augment")
		expect.equal(node.tree, "body")
	end)

	t.test("an augment is listed only as a whole id", function()
		expect.equal(Augments.listed("SteadyAim", "SteadyAim"), true)
		expect.equal(Augments.listed("DoubleJump,SteadyAim", "SteadyAim"), true)
		expect.equal(Augments.listed("SteadyAim,DoubleJump", "SteadyAim"), true)
		expect.equal(Augments.listed("DoubleJump,SteadyAim,DoubleRoll", "SteadyAim"), true)
		expect.equal(Augments.listed("", "SteadyAim"), false)
		expect.equal(Augments.listed("DoubleJump", "SteadyAim"), false)
		expect.equal(Augments.listed("SteadyAimer", "SteadyAim"), false)
		expect.equal(Augments.listed("ReSteadyAim", "SteadyAim"), false)
		expect.equal(Augments.listed("DoubleRoll", "Roll"), false)
		expect.equal(Augments.listed("DoubleRoll,Roll", "Roll"), true) -- found past a longer id
		expect.equal(Augments.listed("DoubleJump", ""), false)
	end)

	t.test("what Skills writes reads back: open slots only", function()
		local build = SkillRules.fresh()
		build.slots = { ["1"] = "DoubleJump", ["2"] = "SteadyAim", ["5"] = "DoubleRoll" }
		local list = Augments.join(SkillRules.slotted(build, "augment", 4))
		expect.equal(Augments.has(playerWith(list), "SteadyAim"), true)
		expect.equal(Augments.has(playerWith(list), "DoubleJump"), true)
		expect.equal(Augments.has(playerWith(list), "DoubleRoll"), false) -- slot 5 without the pass
		expect.equal(Augments.has(playerWith(Augments.join({})), "SteadyAim"), false)
	end)

	t.test("before the save loads nothing is slotted; a broken attribute fails loudly", function()
		expect.equal(Augments.has(playerWith(nil), "SteadyAim"), false)
		local problem = expect.throws(function()
			Augments.has(playerWith(7), "SteadyAim")
		end)
		expect.truthy(string.find(tostring(problem), "not a list", 1, true))
	end)

	t.test("asking for an id that isn't an augment fails loudly", function()
		local problem = expect.throws(function()
			Augments.has(playerWith("SteadyAim"), "SteadyAIm")
		end)
		expect.truthy(string.find(tostring(problem), "not an augment", 1, true))
		expect.throws(function()
			Augments.has(playerWith("Focus"), "Focus") -- a stat, never slotted
		end)
	end)

	t.test("still means on the ground and no faster than standing", function()
		expect.equal(SteadyAim.isStill(Vector3.zero, true), true)
		expect.equal(SteadyAim.isStill(Vector3.new(0.3, 0, -0.3), true), true) -- settling drift
		expect.equal(SteadyAim.isStill(Vector3.new(6, 0, 0), true), false) -- a walk
		expect.equal(SteadyAim.isStill(Vector3.new(0, 50, 0), true), false) -- a jump's first frame
		expect.equal(SteadyAim.isStill(Vector3.zero, false), false) -- the top of a jump
	end)

	t.test("the spread closes over about 0.6 seconds held still, to a pin", function()
		expect.near(SteadyAim.SETTLE_SECONDS, 0.6, 1e-9)
		expect.equal(SteadyAim.share(0), 1)
		expect.near(SteadyAim.share(SteadyAim.SETTLE_SECONDS / 2), 0.5, 1e-9)
		expect.equal(SteadyAim.share(SteadyAim.SETTLE_SECONDS), 0)
		expect.equal(SteadyAim.share(60), 0)
	end)

	t.test("it only narrows, so the server's hip-spread check stays the ceiling", function()
		local last = math.huge
		for step = -2, 20 do
			local share = SteadyAim.share(step * 0.05)
			expect.truthy(share >= 0 and share <= 1)
			expect.truthy(share <= last) -- never opens while still held
			last = share
		end
	end)

	t.test("one-bullet guns close to a pin; a shotgun keeps its pattern", function()
		local seen = {}
		for key, gun in Guns do
			seen[gun.class] = true
			local long = LongGun.spec(key)
			if long == nil then
				expect.equal(gun.class, "Pistol")
			elseif gun.class == "Shotgun" then
				expect.equal(SteadyAim.applies(long.pellets), false)
				expect.equal(SteadyAim.applies(long.signaturePellets), false) -- Both Barrels
			else
				expect.equal(SteadyAim.applies(long.pellets), true)
				expect.equal(SteadyAim.applies(long.signaturePellets), true)
			end
		end
		expect.truthy(seen.Pistol and seen.Rifle and seen.Shotgun)
	end)
end
