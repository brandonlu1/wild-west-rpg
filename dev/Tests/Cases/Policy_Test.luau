-- Tests for Services/Core/Policy, the one reader of Roblox's paid-item rules,
-- and the two services that ask it (Eagles and TradeRules). Every gap fails
-- closed. Lune only: it stands in for PolicyService and the players, which in
-- Studio would rewire the live service. One test waits out a real retry.
return function(t)
	local Players = game:GetService("Players")
	if typeof(Players) ~= "table" then
		return
	end
	local ServerScriptService = game:GetService("ServerScriptService")
	local PolicyService = game:GetService("PolicyService")
	local Services = ServerScriptService.Server.Services
	local Policy = require(Services.Core.Policy)
	local Eagles = require(Services.Economy.Eagles)
	local TradeRules = require(Services.Trading.TradeRules)
	local expect = t.expect

	local added, removing
	Players.PlayerAdded = { Connect = function(_, fn)
		added = fn
	end }
	Players.PlayerRemoving = { Connect = function(_, fn)
		removing = fn
	end }
	Players.GetPlayers = function()
		return {}
	end

	local answers = {} -- player -> what PolicyService does for them
	PolicyService.GetPolicyInfoForPlayerAsync = function(_, player)
		return answers[player]()
	end

	Policy.start()
	local nothing = function() end
	Eagles.init({
		Policy = Policy,
		Saves = { section = nothing },
		Experience = { onLevelChanged = nothing },
		StoryFacts = { onChanged = nothing },
	})
	TradeRules.init({ Policy = Policy })

	local userId = 0
	local function join(answer)
		userId += 1
		local player = { UserId = userId, Parent = Players }
		answers[player] = answer
		added(player)
		return player
	end
	local function says(info)
		return join(function()
			return info
		end)
	end

	local OPEN = { ArePaidRandomItemsRestricted = false, IsPaidItemTradingAllowed = true }

	t.test("an open answer allows both", function()
		local player = says(OPEN)
		expect.truthy(Policy.paidRandomItemsAllowed(player))
		expect.truthy(Policy.paidItemTradingAllowed(player))
		expect.falsy(Eagles.randomRestricted(player))
	end)

	t.test("a restricted or incomplete answer allows neither", function()
		for _, info in { { ArePaidRandomItemsRestricted = true, IsPaidItemTradingAllowed = false }, {} } do
			local player = says(info)
			expect.falsy(Policy.paidRandomItemsAllowed(player))
			expect.falsy(Policy.paidItemTradingAllowed(player))
			expect.truthy(Eagles.randomRestricted(player))
		end
	end)

	t.test("a player who hasn't been read is not allowed", function()
		local stranger = { UserId = 999, Parent = Players }
		expect.falsy(Policy.paidRandomItemsAllowed(stranger))
		expect.falsy(Policy.paidItemTradingAllowed(stranger))
	end)

	t.test("a failed read allows nothing until a retry answers", function()
		local tries = 0
		local player = { UserId = 500, Parent = Players }
		answers[player] = function()
			tries += 1
			if tries == 1 then
				error("Roblox is down")
			end
			return OPEN
		end
		task.spawn(added, player)
		expect.falsy(Policy.paidRandomItemsAllowed(player))
		expect.falsy(Policy.paidItemTradingAllowed(player))
		task.wait(3.5)
		expect.equal(tries, 2)
		expect.truthy(Policy.paidRandomItemsAllowed(player))
	end)

	t.test("an answer that lands after the player left is dropped, and leaving forgets", function()
		local player = join(function()
			return OPEN
		end)
		removing(player)
		expect.falsy(Policy.paidRandomItemsAllowed(player))
		local gone = { UserId = 501, Parent = nil }
		answers[gone] = function()
			return OPEN
		end
		added(gone)
		expect.falsy(Policy.paidItemTradingAllowed(gone))
	end)

	t.test("dollar-bought items trade only where both players' policy allows", function()
		local open, shut = says(OPEN), says({})
		local from = "shop:Tailor"
		expect.equal(TradeRules.itemProblem(open, open, "RidingBoots", from), nil)
		expect.equal(TradeRules.itemProblem(open, shut, "RidingBoots", from), "policy")
		expect.equal(TradeRules.itemProblem(shut, open, "RidingBoots", from), "policy")
		expect.equal(TradeRules.itemProblem(shut, shut, "RidingBoots", "loot:Coyote"), nil)
	end)
end
