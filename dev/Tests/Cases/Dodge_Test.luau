-- Tests for Shared.Movement.Dodge and Services/Progression/DodgeChoice: which
-- move the Dodge input does, and that only a real one is ever saved.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Dodge = require(ReplicatedStorage.Shared.Movement.Dodge)
	local DodgeChoice = require(ServerScriptService.Server.Services.Progression.DodgeChoice)
	local expect = t.expect

	-- The service over stand-ins: `load` runs its loaded listener on a save.
	local function service()
		local saves, dirtied, loaded, intents = {}, {}, nil, {}
		local default
		DodgeChoice.init({
			Saves = {
				section = function(_, makeDefault)
					default = makeDefault
				end,
				onLoaded = function(fn)
					loaded = fn
				end,
				get = function(player)
					return saves[player]
				end,
				dirty = function(player)
					dirtied[player] = (dirtied[player] or 0) + 1
				end,
			},
			UiBridge = {
				on = function(intent, fn)
					intents[intent] = fn
				end,
			},
		})
		return {
			dirtied = dirtied,
			load = function(player, section)
				saves[player] = { dodge = section or default() }
				loaded(player, saves[player])
				return saves[player]
			end,
			pick = function(player, kind)
				return intents["Skills.SetDodge"](player, { kind = kind })
			end,
		}
	end

	local function newPlayer(): any
		local attributes = {}
		return {
			UserId = 1,
			GetAttribute = function(_, name)
				return attributes[name]
			end,
			SetAttribute = function(_, name, value)
				attributes[name] = value
			end,
		}
	end

	t.test("a player dashes until they pick otherwise; a broken attribute fails loudly", function()
		local player = newPlayer()
		expect.equal(Dodge.of(player), "Dash")
		player:SetAttribute(Dodge.ATTRIBUTE, "Roll")
		expect.equal(Dodge.of(player), "Roll")
		player:SetAttribute(Dodge.ATTRIBUTE, "Slide")
		expect.throws(function()
			Dodge.of(player)
		end)
	end)

	t.test("a pick is saved and published", function()
		local s, player = service(), newPlayer()
		local save = s.load(player)
		expect.equal(player:GetAttribute(Dodge.ATTRIBUTE), "Dash")
		expect.truthy(s.pick(player, "Roll"))
		expect.equal(save.dodge.kind, "Roll")
		expect.equal(player:GetAttribute(Dodge.ATTRIBUTE), "Roll")
		expect.equal(s.dirtied[player], 1)
		expect.truthy(s.pick(player, "Roll")) -- no change, nothing to write
		expect.equal(s.dirtied[player], 1)
	end)

	t.test("only a real move is taken, and only once the save is in", function()
		local s, player = service(), newPlayer()
		local ok, why = s.pick(player, "Roll")
		expect.falsy(ok)
		expect.equal(why, "not loaded")
		local save = s.load(player)
		for _, bad in { "Slide", "", 1 } do
			expect.falsy((s.pick(player, bad)))
		end
		expect.equal(save.dodge.kind, "Dash")
	end)

	t.test("a saved move that no longer exists is put back to the dash", function()
		local s, player = service(), newPlayer()
		local save = s.load(player, { kind = "Blink" })
		expect.equal(save.dodge.kind, "Dash")
		expect.equal(player:GetAttribute(Dodge.ATTRIBUTE), "Dash")
		expect.equal(s.dirtied[player], 1)
	end)
end
