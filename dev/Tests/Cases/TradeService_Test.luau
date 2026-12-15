-- Tests for TradeService with stand-in services and players: a request, both
-- offers, confirms, the 3-second lock and the swap, and the refusals (paid
-- items, no room, low level, a stale confirm). Runs one real lock, so it
-- takes a few seconds. Lune only: it starts the service over stand-ins,
-- which in Studio would rewire the live one.
return function(t)
	local Players = game:GetService("Players")
	if typeof(Players) ~= "table" then
		return
	end
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local RunService = game:GetService("RunService")
	local Model = require(ReplicatedStorage.Shared.Inventory.Model)
	local Rules = require(ReplicatedStorage.Shared.Trading.Rules)
	local TradeStore = require(ServerScriptService.Server.Cloud.TradeStore)
	local TradeService = require(ServerScriptService.Server.Services.Trading.TradeService)
	local expect = t.expect

	local EARNED, OTHER = "LuckyHorseshoe", "DrifterHat" -- tradeable, sold for neither Robux nor Eagles

	local everyone, removing = {}, {}
	Players.PlayerRemoving = {
		Connect = function(_, fn)
			table.insert(removing, fn)
		end,
	}
	Players.GetPlayers = function()
		return table.clone(everyone)
	end
	Players.GetPlayerByUserId = function(_, id)
		for _, player in everyone do
			if player.UserId == id then
				return player
			end
		end
		return nil
	end

	local saves, room, screens, toasts, handlers, changedListeners = {}, {}, {}, {}, {}, {}
	local serial = 0
	local function newId()
		serial += 1
		return "s" .. serial
	end

	local function join(userId, name, level)
		local player = { UserId = userId, DisplayName = name, Name = name, Parent = Players, level = level or 10 }
		function player.GetAttribute(self, attribute)
			return if attribute == "Level" then self.level else nil
		end
		saves[player] = { inventory = Model.new(), trades = { escrow = {}, recent = {}, stuck = {} } }
		screens[player], toasts[player] = {}, {}
		table.insert(everyone, player)
		return player
	end

	local function give(player, key, from)
		return Model.grant(saves[player].inventory, key, 1, from or "loot:test", 0, newId).ids[1]
	end

	local function changed(player)
		for _, fn in changedListeners do
			fn(player, false)
		end
	end

	local registry = {
		Saves = {
			get = function(player)
				return saves[player]
			end,
			canWrite = function(player)
				return player.Parent ~= nil
			end,
			saveNow = function()
				return true
			end,
			dirty = function() end,
			section = function() end,
			onLoaded = function() end,
			isOffline = function()
				return true
			end,
		},
		Inventory = {
			bag = function(player)
				local data, out = saves[player].inventory, {}
				for _, id in data.bag do
					local record = data.items[id]
					table.insert(out, { serial = id, key = record.key, count = record.count, from = record.from })
				end
				return out
			end,
			giveable = function(player, serial)
				local data = saves[player].inventory
				if not Model.canGiveAway(data, serial) then
					return nil
				end
				local record = data.items[serial]
				return { serial = serial, key = record.key, count = record.count, from = record.from }
			end,
			detach = function(player, id)
				local record, err = Model.detach(saves[player].inventory, id)
				changed(player)
				return record, err
			end,
			receive = function(player, loose)
				local place, err = Model.receive(saves[player].inventory, loose)
				changed(player)
				return place, err
			end,
			roomForRecords = function(player)
				return room[player] or Model.roomForRecords(saves[player].inventory)
			end,
			onChanged = function(fn)
				table.insert(changedListeners, fn)
			end,
		},
		TradeRules = {
			canTrade = function(player)
				return player.level >= Rules.MIN_LEVEL
			end,
			itemProblem = function(_a, _b, key, from)
				return Rules.itemProblem(key, from, false)
			end,
		},
		TradeLog = (function()
			local store = TradeStore.new({ store = TradeStore.memoryStore() })
			return {
				settle = function(id, proposal)
					return store:settle(id, proposal)
				end,
			}
		end)(),
		UiBridge = {
			on = function(intent, fn)
				handlers[intent] = fn
			end,
			open = function(player, id, data)
				screens[player][id] = data or {}
			end,
			set = function(player, id, data)
				if screens[player][id] then
					screens[player][id] = data
				end
			end,
			close = function(player, id)
				screens[player][id] = nil
			end,
			toast = function(player, text)
				table.insert(toasts[player], text)
			end,
		},
	}
	TradeService.init(registry)
	TradeService.start()

	local function intent(player, name, payload)
		return handlers[name](player, payload or {})
	end

	-- Lets deferred screen pushes run.
	local function settle()
		task.wait()
	end

	local function lastToast(player)
		return toasts[player][#toasts[player]]
	end

	-- Asks and accepts: the two are trading.
	local function open(a, b)
		expect.truthy(intent(a, "PlayerActions.Trade", { player = tostring(b.UserId) }))
		local token = screens[b].TradeRequest.token
		expect.truthy(intent(b, "TradeRequest.Accept", { token = token }))
		expect.truthy(screens[a].Trade)
		expect.truthy(screens[b].Trade)
	end

	local function leave(player)
		table.remove(everyone, table.find(everyone, player))
		for _, fn in removing do
			fn(player)
		end
		player.Parent = nil
	end

	t.test("a full trade: offers, confirms, the lock, then items swap by serial", function()
		local a, b = join(1, "Ann"), join(2, "Bo")
		local horseshoe = give(a, EARNED)
		local hat = give(b, OTHER)
		open(a, b)
		expect.truthy(intent(a, "Trade.Add", { serial = horseshoe }))
		expect.truthy(intent(b, "Trade.Add", { serial = hat }))
		settle()
		expect.equal(screens[a].Trade.mine[1].serial, horseshoe)
		expect.equal(screens[b].Trade.theirs[1].serial, horseshoe)
		expect.equal(screens[b].Trade.theirs[1].item, EARNED) -- the window draws the item's picture from it
		expect.equal(#screens[a].Trade.bag, 0) -- what's offered leaves the bag list
		expect.equal(screens[a].Trade.locking, false)
		local rev = screens[a].Trade.rev
		expect.truthy(intent(a, "Trade.Confirm", { rev = rev }))
		expect.truthy(intent(b, "Trade.Confirm", { rev = rev }))
		settle()
		expect.truthy(screens[a].Trade.theyConfirmed)
		expect.truthy(screens[a].Trade.locking) -- the window counts the lock down
		expect.equal(saves[a].inventory.items[horseshoe].key, EARNED) -- nothing moves during the lock
		task.wait(Rules.LOCK_SECONDS + 0.5)
		expect.equal(saves[b].inventory.items[horseshoe].key, EARNED)
		expect.equal(saves[a].inventory.items[hat].key, OTHER)
		expect.equal(saves[a].inventory.items[horseshoe], nil)
		expect.equal(screens[a].Trade, nil)
		expect.equal(lastToast(a), "Trade done. You got 1 item.")
		expect.equal(saves[a].trades.recent[1] ~= nil, true)
		expect.equal(next(saves[a].trades.escrow), nil)
		leave(a)
		leave(b)
	end)

	t.test("a confirm for offers the screen didn't show is refused", function()
		local a, b = join(3, "Cy"), join(4, "Di")
		local horseshoe = give(a, EARNED)
		local hat = give(b, OTHER)
		open(a, b)
		intent(a, "Trade.Add", { serial = horseshoe })
		settle()
		local seen = screens[a].Trade.rev
		intent(b, "Trade.Add", { serial = hat })
		local ok, words = intent(a, "Trade.Confirm", { rev = seen })
		expect.falsy(ok)
		expect.equal(words, Rules.say("changed"))
		intent(a, "Trade.Cancel")
		expect.equal(screens[b].Trade, nil)
		expect.equal(lastToast(b), "Cy cancelled the trade.")
		leave(a)
		leave(b)
	end)

	t.test("any change resets both confirmations", function()
		local a, b = join(5, "Ed"), join(6, "Flo")
		local horseshoe = give(a, EARNED)
		local hat = give(b, OTHER)
		open(a, b)
		intent(a, "Trade.Add", { serial = horseshoe })
		settle()
		intent(a, "Trade.Confirm", { rev = screens[a].Trade.rev })
		settle()
		expect.truthy(screens[b].Trade.theyConfirmed)
		intent(b, "Trade.Add", { serial = hat })
		settle()
		expect.falsy(screens[b].Trade.theyConfirmed)
		expect.falsy(screens[a].Trade.youConfirmed)
		-- An offered record leaving the bag drops out of the offer.
		Model.detach(saves[a].inventory, horseshoe)
		changed(a)
		settle()
		expect.equal(#screens[b].Trade.theirs, 0)
		intent(b, "Trade.Cancel")
		leave(a)
		leave(b)
	end)

	t.test("paid items stay out of trades", function()
		local a, b = join(7, "Gus"), join(8, "Hal")
		local bought = give(a, EARNED, "buy:Something")
		local dollars = give(a, EARNED, "shop:counter")
		open(a, b)
		settle()
		expect.equal(#screens[a].Trade.bag, 0) -- neither shows as offerable
		local ok, words = intent(a, "Trade.Add", { serial = bought })
		expect.falsy(ok)
		expect.equal(words, Rules.say("paid"))
		expect.equal(select(2, intent(a, "Trade.Add", { serial = dollars })), Rules.say("policy"))
		intent(a, "Trade.Cancel")
		leave(a)
		leave(b)
	end)

	-- The director's check: no room in bag and overflow is refused up front.
	t.test("an offer the other side has no room for is refused", function()
		local a, b = join(9, "Ida"), join(10, "Jo")
		local horseshoe = give(a, EARNED)
		room[b] = 0
		open(a, b)
		local ok, words = intent(a, "Trade.Add", { serial = horseshoe })
		expect.falsy(ok)
		expect.equal(words, Rules.say("their room"))
		room[b] = nil
		intent(a, "Trade.Cancel")
		leave(a)
		leave(b)
	end)

	-- The swap checks room again; each side is told whose bag is full.
	t.test("a bag that fills during the lock stops the swap", function()
		local a, b = join(17, "Max"), join(18, "Ned")
		local horseshoe = give(a, EARNED)
		open(a, b)
		intent(a, "Trade.Add", { serial = horseshoe })
		settle()
		local rev = screens[a].Trade.rev
		expect.truthy(intent(a, "Trade.Confirm", { rev = rev }))
		expect.truthy(intent(b, "Trade.Confirm", { rev = rev }))
		room[b] = 0
		task.wait(Rules.LOCK_SECONDS + 0.5)
		expect.equal(lastToast(a), Rules.say("their room"))
		expect.equal(lastToast(b), Rules.say("no room"))
		expect.equal(saves[a].inventory.items[horseshoe].key, EARNED)
		expect.truthy(screens[a].Trade) -- still open to change the offers
		room[b] = nil
		intent(a, "Trade.Cancel")
		leave(a)
		leave(b)
	end)

	t.test("players below the level minimum can't trade", function()
		local a, b = join(11, "Kit", Rules.MIN_LEVEL - 1), join(12, "Lu")
		local ok, words = intent(a, "PlayerActions.Trade", { player = tostring(b.UserId) })
		expect.falsy(ok)
		expect.equal(words, Rules.say("level"))
		expect.equal(select(2, intent(b, "PlayerActions.Trade", { player = tostring(a.UserId) })), Rules.say("their level"))
		leave(a)
		leave(b)
	end)

	-- The director's check: the sample card's made-up player only works in Studio.
	t.test("the sample card's stand-in player works in Studio only", function()
		local a, b = join(13, "Mo"), join(14, "Ned")
		local isStudio = RunService.IsStudio
		RunService.IsStudio = function()
			return false
		end
		local ok, words = intent(a, "PlayerActions.Trade", { player = "1001" })
		RunService.IsStudio = isStudio
		expect.falsy(ok)
		expect.equal(words, Rules.say("not here"))
		expect.truthy(intent(a, "PlayerActions.Trade", { player = "1001" }))
		expect.truthy(screens[b].TradeRequest)
		intent(b, "TradeRequest.Decline", { token = screens[b].TradeRequest.token })
		expect.equal(select(2, intent(a, "PlayerActions.Trade", { player = tostring(b.UserId) })), Rules.say("asked recently"))
		leave(a)
		leave(b)
	end)

	t.test("leaving cancels the trade for the other player", function()
		local a, b = join(15, "Oz"), join(16, "Pip")
		open(a, b)
		leave(a)
		expect.equal(screens[b].Trade, nil)
		expect.equal(lastToast(b), "Oz left.")
		leave(b)
	end)
end
