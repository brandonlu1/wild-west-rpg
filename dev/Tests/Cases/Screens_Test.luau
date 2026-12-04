-- Tests for ReplicatedStorage.Shared.Screens: the list of every UI surface
-- must hang together (each button's arguments can be filled, every list has
-- a sample row, ids are unique), and the server's payload check only lets
-- through the arguments a button declares, each of its type.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Screens = require(ReplicatedStorage.Shared.Screens)
	local expect = t.expect

	t.test("the surface list has no problems", function()
		-- compared as text so a failure prints every problem
		expect.equal(table.concat(Screens.check(), "\n"), "")
	end)

	t.test("every group has surfaces", function()
		local count = {}
		for _, spec in Screens.list do
			count[spec.group] = (count[spec.group] or 0) + 1
		end
		for _, group in { "hud", "satchel", "screen", "popup", "moment", "world" } do
			expect.equal(group .. " " .. tostring((count[group] or 0) > 0), group .. " true")
		end
	end)

	t.test("looks surfaces and intents up", function()
		expect.equal(Screens.get("Gunsmith").group, "screen")
		expect.equal(Screens.get("Nope"), nil)
		local buy = Screens.intent("Gunsmith.Buy")
		expect.equal(buy.surface, "Gunsmith")
		expect.equal(buy.args.item, "string")
		expect.truthy(Screens.intent("Journal.Open")) -- a tab's open intent
		expect.truthy(Screens.intent("Trade.Cancel")) -- a close intent
		expect.equal(Screens.intent("Settings.Set").args.value, "boolean") -- toggles
	end)

	t.test("clean keeps only declared arguments of the right type", function()
		local cleaned, err = Screens.clean("Shop.Buy", { shop = "GeneralStore", item = "GoldPan", extra = 5 })
		expect.equal(err, nil)
		expect.deepEqual(cleaned, { shop = "GeneralStore", item = "GoldPan" })
	end)

	t.test("clean refuses missing, mistyped and bad numbers", function()
		expect.equal(select(2, Screens.clean("Shop.Buy", { shop = "GeneralStore" })), "bad request")
		expect.equal(select(2, Screens.clean("Shop.Buy", { shop = "GeneralStore", item = 3 })), "bad request")
		expect.equal(select(2, Screens.clean("Skills.Assign", { skill = "QuickDraw", slot = 0 / 0 })), "bad request")
		expect.equal(select(2, Screens.clean("Skills.Assign", { skill = "QuickDraw", slot = math.huge })), "bad request")
		expect.equal(select(2, Screens.clean("Shop.Buy", "not a table")), "bad request")
	end)

	t.test("clean refuses unknown intents and ones handled on the client", function()
		expect.equal(select(2, Screens.clean("Nope.Never", {})), "unknown intent")
		expect.equal(select(2, Screens.clean(42, {})), "bad request")
		expect.equal(select(2, Screens.clean("Compass.OpenMap", {})), "bad request")
	end)

	t.test("clean cuts long text", function()
		local cleaned = Screens.clean("Posse.Invite", { name = string.rep("a", 500) })
		expect.equal(#cleaned.name, 200)
	end)

	t.test("an intent with no arguments takes an empty or missing payload", function()
		expect.deepEqual(Screens.clean("Map.ClearWaypoint", nil), {})
		expect.deepEqual(Screens.clean("Map.ClearWaypoint", { junk = true }), {})
	end)
end
