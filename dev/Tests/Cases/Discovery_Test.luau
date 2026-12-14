-- Tests for Services/Progression/Discovery over a stand-in player: a first
-- visit pays XP and sends the PlaceFound event once, with the place's id.
-- Lune only: it starts the service over stand-ins, which in Studio would
-- rewire the live one. Waits out two real checks.
return function(t)
	local Players = game:GetService("Players")
	if typeof(Players) ~= "table" then
		return
	end
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Discovery = require(ServerScriptService.Server.Services.Progression.Discovery)
	local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)
	local Places = require(ReplicatedStorage.Shared.Tables.Places)
	local expect = t.expect

	local town = Places.byId.Dustwater
	local root = {
		Position = Vector3.new(town.x, 0, town.z),
		IsA = function()
			return true
		end,
	}
	local player = { UserId = 1, Character = { FindFirstChild = function()
		return root
	end } }
	Players.GetPlayers = function()
		return { player }
	end

	local save = { discovery = FoundPlaces.fresh() }
	local events, awards = {}, {}
	Discovery.init({
		Saves = {
			section = function() end,
			onLoaded = function() end,
			dirty = function() end,
			get = function()
				return save
			end,
			canWrite = function()
				return true
			end,
		},
		Experience = {
			award = function(_, source)
				table.insert(awards, source)
			end,
		},
		Metrics = {
			custom = function(who, name, value, field)
				table.insert(events, { who.UserId, name, value, field })
			end,
		},
	})

	t.test("finding a place sends one analytics event naming it", function()
		Discovery.start()
		task.wait(2.4)
		expect.deepEqual(awards, { "discovery" })
		expect.deepEqual(events, { { 1, "PlaceFound", 1, "Dustwater" } })
	end)
end
