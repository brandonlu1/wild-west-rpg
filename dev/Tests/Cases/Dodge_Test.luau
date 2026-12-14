-- Tests for Shared.Movement.Dodge: the Dodge input dashes unless the player
-- wears the Roll skill, read from the Augments attribute like every worn skill.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Augments = require(ReplicatedStorage.Shared.Progression.Augments)
	local Dodge = require(ReplicatedStorage.Shared.Movement.Dodge)
	local expect = t.expect

	local function newPlayer(): any
		local attributes = {}
		return {
			GetAttribute = function(_, name)
				return attributes[name]
			end,
			SetAttribute = function(_, name, value)
				attributes[name] = value
			end,
		}
	end

	t.test("a player dashes until Roll is worn", function()
		local player = newPlayer()
		expect.equal(Dodge.of(player), "Dash") -- the save isn't in yet
		player:SetAttribute(Dodge.ATTRIBUTE, Augments.setOf({ "DoubleRoll", "DoubleJump" }))
		expect.equal(Dodge.of(player), "Dash") -- Double Roll alone doesn't make a roller
		player:SetAttribute(Dodge.ATTRIBUTE, Augments.setOf({ "Roll", "DoubleRoll" }))
		expect.equal(Dodge.of(player), "Roll")
		player:SetAttribute(Dodge.ATTRIBUTE, Augments.setOf({}))
		expect.equal(Dodge.of(player), "Dash") -- taken off
	end)

	t.test("a broken attribute fails loudly", function()
		local player = newPlayer()
		player:SetAttribute(Dodge.ATTRIBUTE, "Roll")
		expect.throws(function()
			Dodge.of(player)
		end)
	end)
end
