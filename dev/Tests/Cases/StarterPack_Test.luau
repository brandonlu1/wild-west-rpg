-- Tests for the Starter Pack: its contents (Tables.StarterPack) are real and
-- exclusive, and Services.Economy.StarterPack gives each part exactly once,
-- keeping what can't land yet for the next try. The service runs on stand-ins.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Contents = require(ReplicatedStorage.Shared.Tables.StarterPack)
	local Items = require(ReplicatedStorage.Shared.Tables.Items)
	local Looks = require(ReplicatedStorage.Shared.Tables.Looks)
	local GearMesh = require(ReplicatedStorage.Shared.Tables.GearMesh)
	local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
	local Vendors = require(ReplicatedStorage.Shared.Tables.Vendors)
	local StarterPack = require(ServerScriptService.Server.Services.Economy.StarterPack)
	local expect = t.expect

	-- One player and the systems the pack goes into.
	local function world()
		local got = { eagles = 0, dollars = 0, items = {}, horses = {}, loaded = true, bagFull = false }
		local save = {}
		local onLoaded
		StarterPack.init({
			Saves = {
				section = function(name, new)
					save[name] = new()
				end,
				onLoaded = function(fn)
					onLoaded = fn
				end,
				dirty = function() end,
			},
			UiBridge = { toast = function() end },
			Inventory = {
				roomFor = function()
					return if got.loaded then 1 else nil
				end,
				grant = function(_, key, count)
					if got.bagFull then
						return nil, "overflow full"
					end
					got.items[key] = (got.items[key] or 0) + count
					return { placed = count }, nil
				end,
			},
			Eagles = {
				balance = function()
					return got.eagles
				end,
				grantBought = function(_, amount)
					got.eagles += amount
					return true, nil
				end,
			},
			Wallet = {
				balance = function()
					return got.dollars
				end,
				pay = function(_, amount)
					got.dollars += amount
					return true, nil
				end,
			},
			Stables = {
				free = function()
					return 0 -- full: a bought horse lands all the same
				end,
				addBought = function(_, coat)
					table.insert(got.horses, coat)
					return "serial", nil
				end,
			},
		})
		StarterPack.start()
		local player = { UserId = 1 }
		onLoaded(player, save)
		return player, got, function()
			onLoaded(player, save) -- a rejoin reads the same save
		end
	end

	local function expectAll(got)
		expect.equal(got.eagles, Contents.eagles)
		expect.equal(got.dollars, Contents.dollars)
		expect.deepEqual(got.horses, { Contents.horseCoat })
		for _, key in Contents.outfit do
			expect.equal(got.items[key], 1)
		end
	end

	t.test("the contents are design p6's, in things only the pack gives", function()
		expect.equal(Contents.eagles, 300)
		expect.equal(Contents.dollars, 2000)
		for _, key in Contents.outfit do
			local item = Items[key]
			expect.equal(item.kind, "Cosmetic")
			expect.equal(item.tradeable, false) -- nothing bought with Robux can be traded
			for piece in Looks[item.look].pieces do
				expect.truthy(GearMesh.pieces[piece])
			end
		end
		expect.truthy(Horse.COATS[Contents.horseCoat])
		expect.equal(table.find(Horse.COAT_ORDER, Contents.horseCoat), nil)
		for _, vendor in Vendors do
			for _, row in vendor.horses or {} do
				expect.truthy(row.coat ~= Contents.horseCoat)
			end
		end
	end)

	t.test("every part is given once, however often it's delivered", function()
		local player, got, rejoin = world()
		expect.truthy(StarterPack.deliver(player))
		expect.truthy(StarterPack.deliver(player))
		rejoin()
		expect.truthy(StarterPack.deliver(player))
		expectAll(got)
	end)

	t.test("parts that can't land stay owed and arrive later, once", function()
		local player, got, rejoin = world()
		got.bagFull = true
		local ok, owed = StarterPack.deliver(player)
		expect.equal(ok, false)
		for _, key in Contents.outfit do
			expect.truthy(string.find(owed :: string, `{key}: overflow full`, 1, true))
		end
		expect.equal(got.eagles, Contents.eagles)
		rejoin()
		got.bagFull = false
		expect.truthy(StarterPack.deliver(player))
		expectAll(got)
	end)

	t.test("nothing is given until every system has loaded", function()
		local player, got = world()
		got.loaded = false
		local ok, why = StarterPack.deliver(player)
		expect.equal(ok, false)
		expect.equal(why, "not loaded")
		expect.equal(got.eagles + got.dollars + #got.horses, 0)
		expect.equal(select(2, StarterPack.deliver({ UserId = 2 })), "not loaded")
	end)
end
