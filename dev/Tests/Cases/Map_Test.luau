-- Tests for Server Progression/Map: its buttons and what it sends the Map tab
-- and the compass, with stand-in saves, discoveries and players. Lune only: it
-- calls init and start, which in Studio would rewire the live service.
return function(t)
	if typeof(game:GetService("Players")) ~= "table" then
		return
	end
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)
	local Places = require(ReplicatedStorage.Shared.Tables.Places)
	local Map = require(ServerScriptService.Server.Services.Progression.Map)
	local expect = t.expect

	local coyotes = Places.byId.CoyoteRange
	local handlers: { [string]: any } = {}
	local loaded: (any, any) -> ()
	local foundListener: (any) -> ()
	local sent: { [string]: any } = {}
	local writable = true
	local dirtied = 0

	local found = FoundPlaces.fresh()
	FoundPlaces.mark(found, "CoyoteRange")
	local save: any = {}

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	local character = Instance.new("Model")
	root.Parent = character
	local player: any = { UserId = 1, Character = character }

	local function standAt(x: number, z: number)
		root.Position = Vector3.new(x, 0, z)
	end

	Map.init({
		Saves = {
			section = function(name: string, fresh: () -> any)
				save[name] = fresh()
			end,
			onLoaded = function(fn)
				loaded = fn
			end,
			get = function()
				return save
			end,
			canWrite = function()
				return writable
			end,
			dirty = function()
				dirtied += 1
			end,
		},
		UiBridge = {
			on = function(intent: string, handler: any)
				handlers[intent] = handler
			end,
			set = function(_, id: string, data: any)
				sent[id] = data
			end,
		},
		Discovery = {
			found = function()
				return found
			end,
			onFound = function(fn)
				foundListener = fn
			end,
		},
	})
	Map.start()

	t.test("a join with no waypoint sends nothing", function()
		standAt(coyotes.x + 2000, coyotes.z)
		loaded(player, save)
		expect.equal(next(sent), nil)
	end)

	t.test("a saved waypoint is back on the compass at join", function()
		save.waypoint = { place = "CoyoteRange" }
		loaded(player, save)
		expect.equal(sent.Compass.objective, coyotes.name)
		save.waypoint = {}
		sent.Compass = {}
	end)

	t.test("opening the tab lists the found places", function()
		expect.truthy(handlers["Map.Open"](player, {}))
		expect.equal(#sent.Map.places, 1)
		expect.equal(sent.Map.waypoint, nil)
	end)

	t.test("picking a found place pins it; clearing unpins it", function()
		expect.truthy(handlers["Map.Waypoint"](player, { place = "CoyoteRange" }))
		expect.equal(sent.Compass.objective, coyotes.name)
		expect.equal(sent.Map.waypoint, coyotes.name)
		expect.truthy(dirtied > 0)
		expect.truthy(handlers["Map.ClearWaypoint"](player, {}))
		expect.deepEqual(sent.Compass, {})
		expect.equal(sent.Map.waypoint, nil)
	end)

	t.test("an unfound place is refused", function()
		local ok, err = handlers["Map.Waypoint"](player, { place = "Dustwater" })
		expect.falsy(ok)
		expect.equal(err, "bad request")
		expect.deepEqual(sent.Compass, {})
	end)

	t.test("picking the place you're standing in leaves no pin", function()
		standAt(coyotes.x, coyotes.z)
		expect.truthy(handlers["Map.Waypoint"](player, { place = "CoyoteRange" }))
		expect.deepEqual(sent.Compass, {})
		expect.equal(save.waypoint.place, nil)
		standAt(coyotes.x + 2000, coyotes.z)
	end)

	t.test("a new find adds its Map row", function()
		FoundPlaces.mark(found, "Dustwater")
		foundListener(player)
		expect.equal(#sent.Map.places, 2)
	end)

	t.test("nothing changes once the last save is on its way", function()
		writable = false
		local ok = handlers["Map.Waypoint"](player, { place = "CoyoteRange" })
		writable = true
		expect.falsy(ok)
		expect.equal(save.waypoint.place, nil)
	end)
end
