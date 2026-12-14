-- Tests for ReplicatedStorage.Shared.Trading.Rules: what may be offered in
-- a trade (Robux and Eagle buys never; dollar buys only where Roblox's
-- policy allows) and whether a player has room for what they'd get.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Rules = require(ReplicatedStorage.Shared.Trading.Rules)
	local EagleShop = require(ReplicatedStorage.Shared.Tables.EagleShop)
	local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
	local Items = require(ReplicatedStorage.Shared.Tables.Items)
	local StarterPack = require(ReplicatedStorage.Shared.Tables.StarterPack)
	local Vendors = require(ReplicatedStorage.Shared.Tables.Vendors)
	local expect = t.expect

	local EARNED = "LuckyHorseshoe" -- a tradeable kind that isn't sold for Robux or Eagles
	local FOUND = "loot:bandit"

	local function isPaidKind(key: string): boolean
		return Rules.itemProblem(key, FOUND, true) == "paid"
	end

	t.test("the test's earned item is tradeable and not sold for Robux or Eagles", function()
		expect.equal(Items[EARNED].tradeable, true)
		expect.falsy(isPaidKind(EARNED))
	end)

	-- Found, looted or crafted: tradeable either way the policy goes.
	t.test("an earned item may be offered", function()
		expect.equal(Rules.itemProblem(EARNED, FOUND, false), nil)
		expect.equal(Rules.itemProblem(EARNED, "starter", true), nil)
	end)

	-- Every kind sold for Eagles or in the Robux Starter Pack is paid, however a copy came.
	t.test("kinds sold for Robux or Eagles are never tradeable", function()
		for _, row in EagleShop do
			if row.item then
				expect.equal(Rules.itemProblem(row.item, FOUND, true), "paid")
			end
		end
		for _, key in StarterPack.outfit do
			expect.equal(Rules.itemProblem(key, "story:start", true), "paid")
		end
	end)

	-- A copy that came from an Eagle purchase or a Robux pack is paid, whatever its kind.
	-- Built with the reasons' own builders, so renaming one can't quietly open trading.
	t.test("a copy bought with Robux or Eagles is never tradeable", function()
		expect.equal(Rules.itemProblem(EARNED, Flows.buy("Something"), true), "paid")
		expect.equal(Rules.itemProblem(EARNED, Flows.pack("Bundle"), true), "paid")
	end)

	-- No known source fails closed.
	t.test("a copy with no source counts as bought", function()
		expect.equal(Rules.itemProblem(EARNED, nil, true), "paid")
		expect.equal(Rules.itemProblem(EARNED, 5, true), "paid")
	end)

	-- Dollar buys follow Roblox's paid-item policy for both players.
	t.test("a dollar buy trades only where the policy allows", function()
		expect.equal(Rules.itemProblem(EARNED, "shop:counter1", false), "policy")
		expect.equal(Rules.itemProblem(EARNED, "shop:counter1", true), nil)
	end)

	-- A bought copy can join a found stack and keep the stack's source, so a
	-- stacking kind the counters sell follows the policy however its stack began.
	t.test("a stacking kind the counters sell follows the policy whatever its source", function()
		local stacking = nil
		for _, vendor in Vendors do
			for _, row in vendor.sells or {} do
				local def = Items[row.item]
				if def and (def.stack or 1) > 1 and def.tradeable and not isPaidKind(row.item) then
					stacking = row.item
				end
			end
		end
		expect.truthy(stacking)
		expect.equal(Rules.itemProblem(stacking, FOUND, false), "policy")
		expect.equal(Rules.itemProblem(stacking, FOUND, true), nil)
		expect.equal(Rules.itemProblem(EARNED, FOUND, false), nil) -- a kind that doesn't stack keeps its own source
	end)

	t.test("untradeable and unknown kinds are refused", function()
		expect.equal(Items.Peacekeeper.tradeable, false)
		expect.equal(Rules.itemProblem("Peacekeeper", FOUND, true), "untradeable")
		expect.equal(Rules.itemProblem("NoSuchThing", FOUND, true), "unknown item")
	end)

	-- Room counts what leaves as well as what arrives.
	t.test("room counts the records given away", function()
		expect.truthy(Rules.hasRoom(0, 2, 2))
		expect.truthy(Rules.hasRoom(1, 0, 1))
		expect.falsy(Rules.hasRoom(1, 0, 2))
		expect.falsy(Rules.hasRoom(0, 1, 2))
	end)

	t.test("every code has words", function()
		for _, code in { "paid", "policy", "untradeable", "no room", "their room", "changed", "busy", "level", "their invite" } do
			expect.truthy(Rules.say(code) ~= code)
		end
		expect.equal(Rules.say("something new"), "something new")
		expect.equal(Rules.say(nil), "That didn't work.")
	end)
end
