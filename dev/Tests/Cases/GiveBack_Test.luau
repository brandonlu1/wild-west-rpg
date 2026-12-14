-- Tests that what a vendor or a quest gives back keeps where it came from
-- (bought or found): the real Inventory, Vendors and Quests services over
-- stand-in saves, purse and players, with each give-back forced to happen.
-- Lune only: it starts the services over stand-ins, which in Studio would
-- rewire the live ones.
return function(t)
	local Players = game:GetService("Players")
	if typeof(Players) ~= "table" then
		return
	end
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local RunService = game:GetService("RunService")
	local Net = require(ReplicatedStorage.Shared.Net)
	local QuestModel = require(ReplicatedStorage.Shared.Quests.Model)
	local Services = ServerScriptService.Server.Services
	local Inventory = require(Services.Trading.Inventory)
	local Vendors = require(Services.Economy.Vendors)
	local Quests = require(Services.Quests.Quests)
	local expect = t.expect

	local never = { Connect = function() end }
	Players.PlayerAdded = never
	Players.GetPlayers = function()
		return {}
	end
	RunService.Heartbeat = never
	Net.on = function() end -- no remotes outside a running game

	local loaders, intents, logged = {}, {}, {}
	local purse = { paymentsLeft = math.huge }
	local nothing = function() end
	local registry = {
		Saves = {
			section = nothing,
			dirty = nothing,
			onLoaded = function(fn)
				table.insert(loaders, fn)
			end,
		},
		TradeLog = {
			record = function(entry)
				table.insert(logged, entry)
			end,
		},
		Inventory = Inventory,
		Wallet = {
			balance = function()
				return 0
			end,
			canTake = function()
				return true
			end,
			pay = function()
				if purse.paymentsLeft <= 0 then
					return false, "forced"
				end
				purse.paymentsLeft -= 1
				return true
			end,
			onChanged = nothing,
		},
		UiBridge = {
			on = function(intent, fn)
				intents[intent] = fn
			end,
			open = nothing,
			set = nothing,
			moment = nothing,
		},
		LiveConfig = {
			isOn = function()
				return true
			end,
		},
		Stables = { list = nothing, onChanged = nothing, count = function()
			return 0
		end },
		Experience = {
			level = function()
				return 30
			end,
			award = function()
				return 0
			end,
			onLevelChanged = nothing,
		},
		KillTallies = { count = function()
			return 0
		end, onChanged = nothing },
		StoryFacts = { has = function()
			return false
		end, set = function()
			return true
		end, onChanged = nothing },
	}
	for _, service in { Inventory, Vendors, Quests } do
		service.init(registry)
	end
	for _, service in { Inventory, Vendors, Quests } do
		service.start()
	end

	-- A player at a counter whose bag holds exactly `records` (serial -> record, in `order`).
	local userId = 0
	local function join(records, order)
		userId += 1
		local root = {
			Position = Vector3.new(0, 0, 0),
			IsA = function()
				return true
			end,
		}
		local player = {
			UserId = userId,
			Name = "p" .. userId,
			Parent = Players,
			CharacterRemoving = never,
			Character = { FindFirstChild = function()
				return root
			end },
			GetAttribute = nothing,
			SetAttribute = nothing,
		}
		local save = { inventory = { items = records, bag = order, starterGiven = true } }
		for _, load in loaders do
			load(player, save)
		end
		return player, save.inventory
	end

	local function record(key, count, from)
		return { key = key, count = count, got = 10, from = from }
	end

	t.test("a sale that can't pay gives the record back as it was", function()
		local player, data = join({ a = record("RidingBoots", 1, "shop:Tailor") }, { "a" })
		assert(Vendors.open(player, "GeneralStore"))
		purse.paymentsLeft = 0
		local ok, err = intents["Shop.Sell"](player, { shop = "GeneralStore", serial = "a" })
		purse.paymentsLeft = math.huge
		expect.falsy(ok)
		expect.equal(err, "forced")
		expect.deepEqual(data.items, { a = record("RidingBoots", 1, "shop:Tailor") })
		expect.deepEqual(data.bag, { "a" })
		expect.equal(logged[#logged].to, "user:" .. player.UserId)
		expect.equal(logged[#logged].serial, "a")
	end)

	t.test("a sell-all that stops paying gives back only the unpaid lines, sources kept", function()
		local player, data = join({
			c = record("CopperOre", 5, "mining"),
			s = record("SilverOre", 4, "shop:Trapper"),
			g = record("GoldOre", 3, "loot:Coyote"),
		}, { "c", "s", "g" })
		assert(Vendors.open(player, "Assay"))
		purse.paymentsLeft = 1
		local ok = intents["Assay.SellAll"](player, {})
		purse.paymentsLeft = math.huge
		expect.falsy(ok)
		local left = 0
		local before = { c = record("CopperOre", 5, "mining"), s = record("SilverOre", 4, "shop:Trapper"), g = record("GoldOre", 3, "loot:Coyote") }
		for serial, held in data.items do
			left += 1
			expect.deepEqual(held, before[serial])
		end
		expect.equal(left, 2) -- the line that was paid for stays sold
		expect.equal(#data.bag, 2)
	end)

	t.test("a hand-in that can't finish gives the items back as they were", function()
		local player, data = join({
			few = record("CoyoteHide", 3, "loot:Coyote"),
			more = record("CoyoteHide", 4, "shop:Trapper"),
		}, { "few", "more" })
		assert(Quests.take(player, "CoyoteHides"))
		local finish = QuestModel.finish
		QuestModel.finish = function()
			return nil
		end
		local handed = Quests.turnIn(player, "trapper")
		QuestModel.finish = finish
		expect.equal(#handed, 0)
		expect.deepEqual(data.items, {
			few = record("CoyoteHide", 3, "loot:Coyote"),
			more = record("CoyoteHide", 4, "shop:Trapper"),
		})
		expect.equal(#data.bag, 2)
	end)
end
