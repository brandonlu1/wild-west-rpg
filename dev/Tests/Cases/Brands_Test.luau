-- Tests for owned Brands: the pool at every rarity (Tables.Brands), mastery's
-- curve and Power (Shared.Brands.Mastery), the save rules for owning,
-- slotting and swapping (Shared.Brands.Owned), and the simulation's real
-- cooldown, the charge fighting earns and high noon (Shared.Movement.Brand).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Workspace = game:GetService("Workspace")
	local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
	local DayClock = require(ReplicatedStorage.Shared.Util.DayClock)
	local DayTuning = require(ReplicatedStorage.Shared.Tables.DayTuning)
	local Mastery = require(ReplicatedStorage.Shared.Brands.Mastery)
	local Owned = require(ReplicatedStorage.Shared.Brands.Owned)
	local Brand = require(ReplicatedStorage.Shared.Movement.Brand)
	local expect = t.expect

	local DUST = Brands.get("DustDevil") :: Brands.Brand
	local LASTS = Brands.lasts(DUST)
	local COOLDOWN = DUST.cooldown
	local MOST = COOLDOWN * Brands.CHARGE.most

	-- Runs `fn` with the day clock standing still at `hour`, then puts it back.
	local function atHour(hour: number, fn: () -> ())
		local running, start = DayTuning.running, DayTuning.startHour
		DayTuning.running, DayTuning.startHour = false, hour
		local ok, err = pcall(fn)
		DayTuning.running, DayTuning.startHour = running, start
		if not ok then
			error(err, 0)
		end
	end

	local function carrying(key: string): Model
		local character = Instance.new("Model")
		character:SetAttribute("Brand", key)
		return character
	end

	-- The pool --------------------------------------------------------------

	t.test("the pool has Brands at every rarity, and only Dust Devil and Deadeye are playable", function()
		local byRarity = {}
		local playable = {}
		for key, entry in Brands.pool do
			expect.equal(entry.key, key)
			byRarity[entry.rarity] = (byRarity[entry.rarity] or 0) + 1
			if entry.playable then
				table.insert(playable, key)
			end
			-- Playable is exactly "has a row with every number its power needs".
			expect.equal(Brands.get(key) ~= nil, entry.playable)
			expect.equal(Brands.entry(key), entry)
		end
		for _, rarity in Brands.RARITIES do
			expect.truthy((byRarity[rarity] or 0) >= 2)
		end
		table.sort(playable)
		expect.deepEqual(playable, { "Deadeye", "DustDevil" })
		expect.equal(Brands.pool.DeadMansHand.rarity, "Legendary")
		expect.falsy(Brands.pool.DeadMansHand.playable)
		expect.equal(Brands.get("DeadMansHand"), nil)
		expect.equal(Brands.entry("Nope"), nil)
		expect.equal(Brands.entry(7), nil)
	end)

	t.test("Common and Rare are passives, Epic and Legendary actives; the order is by rarity then name", function()
		for _, entry in Brands.pool do
			local active = entry.rarity == "Epic" or entry.rarity == "Legendary"
			expect.equal(entry.effect, if active then "active" else "passive")
		end
		expect.equal(#Brands.POOL_ORDER, (function()
			local n = 0
			for _ in Brands.pool do
				n += 1
			end
			return n
		end)())
		for i = 2, #Brands.POOL_ORDER do
			local a, b = Brands.pool[Brands.POOL_ORDER[i - 1]], Brands.pool[Brands.POOL_ORDER[i]]
			local ra, rb = table.find(Brands.RARITIES, a.rarity) :: number, table.find(Brands.RARITIES, b.rarity) :: number
			expect.truthy(ra < rb or (ra == rb and a.name < b.name))
		end
	end)

	t.test("the playable Legendaries have a real cooldown, not the 2-second dev one", function()
		for _, brand in Brands.list do
			expect.equal(brand.cooldown, 90)
		end
	end)

	-- Mastery ---------------------------------------------------------------

	t.test("mastery: 100 xp to level 2, 25 more each level, 13,050 to the cap at 30", function()
		expect.equal(Mastery.xpToNext(1), 100)
		expect.equal(Mastery.xpToNext(2), 125)
		expect.equal(Mastery.xpToNext(29), 800)
		expect.equal(Mastery.xpToNext(30), 0)
		expect.equal(Mastery.totalXp(), 13050)
		expect.deepEqual({ Mastery.levelOf(0) }, { 1, 0, 100 })
		expect.deepEqual({ Mastery.levelOf(99.5) }, { 1, 99.5, 100 })
		expect.deepEqual({ Mastery.levelOf(100) }, { 2, 0, 125 })
		expect.deepEqual({ Mastery.levelOf(230) }, { 3, 5, 150 })
		expect.deepEqual({ Mastery.levelOf(13049) }, { 29, 799, 800 })
		expect.deepEqual({ Mastery.levelOf(13050) }, { 30, 0, 0 })
		expect.deepEqual({ Mastery.levelOf(1e9) }, { 30, 0, 0 })
		-- Broken numbers read as nothing earned.
		expect.deepEqual({ Mastery.levelOf(-5) }, { 1, 0, 100 })
		expect.deepEqual({ Mastery.levelOf(0 / 0) }, { 1, 0, 100 })
	end)

	t.test("Power climbs evenly from 1 at level 1 to 10 at the cap, and feeds Brands.scaled", function()
		expect.equal(Mastery.power(1), 1)
		expect.equal(Mastery.power(30), 10)
		expect.equal(Mastery.power(0), 1)
		expect.equal(Mastery.power(99), 10)
		for level = 2, 30 do
			expect.truthy(Mastery.power(level) > Mastery.power(level - 1))
		end
		local top = Brands.scaled(DUST, Mastery.power(30))
		expect.near(top.damage, DUST.damage * (1 + DUST.damagePerPower * 9), 1e-9)
		expect.truthy(top.radius > DUST.radius)
	end)

	t.test("a hit earns a tenth of the Brand's base damage: a whole Dust Devil on one target is 13", function()
		expect.near(Mastery.hitXp(DUST), 0.6, 1e-9)
		expect.near(Mastery.hitXp(DUST) * Brands.shots(DUST), 13.2, 1e-9)
		expect.near(Mastery.hitXp(Brands.get("Deadeye") :: Brands.Brand), 10, 1e-9)
	end)

	-- Owned ------------------------------------------------------------------

	t.test("a granted playable Brand fills an empty slot 1; a second does not push it out", function()
		local save = Owned.fresh()
		expect.equal(Owned.carried(save, 1), nil)
		expect.truthy(Owned.grant(save, "Deadeye"))
		expect.equal(save.slots["1"], "Deadeye")
		expect.truthy(Owned.grant(save, "DustDevil"))
		expect.equal(save.slots["1"], "Deadeye")
		expect.equal(save.slots["2"], nil)
		expect.falsy(Owned.grant(save, "Deadeye")) -- already theirs
		expect.deepEqual(save.owned.Deadeye, { xp = 0 })
		expect.equal(Owned.carried(save, 1), "Deadeye")
	end)

	t.test("a Brand that isn't playable yet is owned but never slotted or carried", function()
		local save = Owned.fresh()
		expect.truthy(Owned.grant(save, "Quickhand"))
		expect.deepEqual(save.owned.Quickhand, { xp = 0 })
		expect.equal(save.slots["1"], nil)
		expect.equal(Owned.equip(save, 1, "Quickhand", 1), "that Brand can't be used yet")
		expect.equal(Owned.carried(save, 1), nil)
		-- A playable one granted later still takes the empty slot.
		Owned.grant(save, "DustDevil")
		expect.equal(save.slots["1"], "DustDevil")
		expect.throws(function()
			Owned.grant(save, "NotABrand")
		end)
	end)

	t.test("equip: only an owned, playable Brand, only into an open slot; it trades places", function()
		local save = Owned.fresh()
		Owned.grant(save, "DustDevil")
		expect.equal(Owned.equip(save, 1, "Deadeye", 1), "you don't own that Brand")
		Owned.grant(save, "Deadeye")
		expect.equal(Owned.equip(save, 2, "Deadeye", 1), "that slot isn't open")
		expect.equal(Owned.equip(save, 3, "Deadeye", 2), "no such slot")
		expect.equal(Owned.equip(save, 2, "Deadeye", 2), nil)
		expect.deepEqual(save.slots, { ["1"] = "DustDevil", ["2"] = "Deadeye" })
		-- Into the slot the other one holds: they trade places.
		expect.equal(Owned.equip(save, 1, "Deadeye", 2), nil)
		expect.deepEqual(save.slots, { ["1"] = "Deadeye", ["2"] = "DustDevil" })
		expect.equal(Owned.equip(save, 1, "Deadeye", 2), nil) -- already there
		expect.deepEqual(save.slots, { ["1"] = "Deadeye", ["2"] = "DustDevil" })
	end)

	t.test("swap needs the second slot and something in it; Q follows it", function()
		local save = Owned.fresh()
		Owned.grant(save, "DustDevil")
		Owned.grant(save, "Deadeye")
		expect.equal(Owned.swap(save, 1), "you have one Brand slot")
		expect.equal(Owned.swap(save, 2), "the other slot is empty")
		Owned.equip(save, 2, "Deadeye", 2)
		expect.equal(Owned.carried(save, 2), "DustDevil")
		expect.equal(Owned.swap(save, 2), nil)
		expect.equal(save.onQ, 2)
		expect.equal(Owned.carried(save, 2), "Deadeye")
		-- The pass gone: back to slot 1, whatever onQ says.
		expect.equal(Owned.carried(save, 1), "DustDevil")
		expect.equal(Owned.swap(save, 2), nil)
		expect.equal(save.onQ, 1)
	end)

	t.test("carried falls back to the other open slot when Q's holds nothing usable", function()
		local save = Owned.fresh()
		Owned.grant(save, "Deadeye")
		save.onQ = 2
		expect.equal(Owned.carried(save, 2), "Deadeye")
		save.slots["2"] = "Quickhand" -- not playable
		save.owned.Quickhand = { xp = 0 }
		expect.equal(Owned.carried(save, 2), "Deadeye")
	end)

	t.test("addXp levels only an owned Brand and reports the levels around the gain", function()
		local save = Owned.fresh()
		expect.deepEqual({ Owned.addXp(save, "DustDevil", 50) }, { nil, nil })
		Owned.grant(save, "DustDevil")
		expect.deepEqual({ Owned.addXp(save, "DustDevil", 90) }, { 1, 1 })
		expect.deepEqual({ Owned.addXp(save, "DustDevil", 20) }, { 1, 2 })
		expect.near(save.owned.DustDevil.xp, 110, 1e-9)
		expect.deepEqual({ Owned.addXp(save, "DustDevil", -5) }, { nil, nil })
		expect.deepEqual({ Owned.addXp(save, "DustDevil", 0 / 0) }, { nil, nil })
		expect.near(save.owned.DustDevil.xp, 110, 1e-9)
	end)

	t.test("repair keeps every owned Brand, even one gone from the pool, and fixes the rest", function()
		local save, fixes = Owned.repair({
			owned = { DustDevil = { xp = 40 }, Retired = { xp = 5 }, Deadeye = { xp = "lots" }, [3] = { xp = 1 } },
			slots = { ["1"] = "Deadeye", ["2"] = "Deadeye", ["7"] = "DustDevil" },
			onQ = 5,
		})
		expect.deepEqual(save.owned, { DustDevil = { xp = 40 }, Retired = { xp = 5 }, Deadeye = { xp = 0 } })
		expect.deepEqual(save.slots, { ["1"] = "Deadeye" })
		expect.equal(save.onQ, 1)
		expect.equal(#fixes, 5)
		-- One gone from the pool is kept but never carried.
		local kept = Owned.repair({ owned = { Retired = { xp = 5 } }, slots = { ["1"] = "Retired" }, onQ = 1 })
		expect.equal(kept.slots["1"], "Retired")
		expect.equal(Owned.carried(kept, 1), nil)
		-- A slot naming a Brand they don't own is emptied.
		local stray = Owned.repair({ owned = {}, slots = { ["1"] = "DustDevil" }, onQ = 1 })
		expect.deepEqual(stray.slots, {})
		local clean, none = Owned.repair(Owned.fresh())
		expect.deepEqual(clean, Owned.fresh())
		expect.equal(#none, 0)
		local fresh = Owned.repair(nil)
		expect.deepEqual(fresh, Owned.fresh())
	end)

	-- The cooldown, the charge and high noon ---------------------------------

	t.test("the cooldown runs from the end of the use; fighting takes time off it", function()
		local c = carrying("DustDevil")
		expect.equal(Brand.cooldownLeft(c, 5), 0) -- never used
		c:SetAttribute("BrandStart", 0)
		expect.near(Brand.cooldownLeft(c, LASTS), COOLDOWN, 1e-9)
		expect.near(Brand.cooldownLeft(c, LASTS + 30), COOLDOWN - 30, 1e-9)
		expect.equal(Brand.cooldownLeft(c, LASTS + COOLDOWN), 0)
		-- 20 seconds earned by fighting: 20 seconds sooner.
		c:SetAttribute("BrandEarned", 20)
		expect.near(Brand.charge(c), 20, 1e-9)
		expect.near(Brand.cooldownLeft(c, LASTS + 30), COOLDOWN - 50, 1e-9)
		-- Only what was earned since the use began counts.
		c:SetAttribute("BrandSpentAt", 15)
		expect.near(Brand.cooldownLeft(c, LASTS + 30), COOLDOWN - 35, 1e-9)
	end)

	t.test("fighting takes off at most two thirds: a Legendary is never back under 30 s", function()
		local c = carrying("DustDevil")
		c:SetAttribute("BrandStart", 0)
		c:SetAttribute("BrandEarned", 10000)
		expect.near(Brand.charge(c), MOST, 1e-9)
		expect.near(MOST, 60, 1e-9)
		expect.near(Brand.cooldownLeft(c, LASTS + 29), 1, 1e-9)
		expect.equal(Brand.cooldownLeft(c, LASTS + 30), 0)
		-- Earned going backwards (a broken value) never adds time.
		c:SetAttribute("BrandSpentAt", 20000)
		expect.equal(Brand.charge(c), 0)
	end)

	t.test("Studio's DevBrandCooldown replaces the cooldown until cleared", function()
		local c = carrying("DustDevil")
		c:SetAttribute("BrandStart", 0)
		Workspace:SetAttribute("DevBrandCooldown", 2)
		local ok, err = pcall(function()
			expect.equal(Brand.cooldownOf(DUST), 2)
			expect.near(Brand.cooldownLeft(c, LASTS + 1), 1, 1e-9)
		end)
		Workspace:SetAttribute("DevBrandCooldown", nil)
		if not ok then
			error(err, 0)
		end
		expect.equal(Brand.cooldownOf(DUST), COOLDOWN)
	end)

	t.test("high noon: no Brand from 12:00 until 13:00", function()
		expect.falsy(Brands.quietAt(11.99))
		expect.truthy(Brands.quietAt(12))
		expect.truthy(Brands.quietAt(12.99))
		expect.falsy(Brands.quietAt(13))
		expect.falsy(Brands.quietAt(0))
		atHour(12.5, function()
			expect.truthy(Brand.isQuiet())
		end)
		atHour(9, function()
			expect.falsy(Brand.isQuiet())
			expect.deepEqual({ Brand.quietLeft() }, { 0, DayClock.secondsAt(13) - DayClock.secondsAt(12) })
		end)
	end)

	t.test("the slot counts down the cooldown, or the rest of high noon when that ends later", function()
		local c = carrying("DustDevil")
		local hour = DayClock.secondsAt(13) - DayClock.secondsAt(12) -- real seconds in an hour at noon
		atHour(12.5, function()
			expect.deepEqual({ Brand.readyIn(c, 100) }, { hour / 2, hour }) -- ready, but noon
			c:SetAttribute("BrandStart", 100 - LASTS - (COOLDOWN - (hour / 2 + 10)))
			local left, total = Brand.readyIn(c, 100)
			expect.near(left, hour / 2 + 10, 1e-6)
			expect.equal(total, COOLDOWN)
		end)
		atHour(9, function()
			c:SetAttribute("BrandStart", nil)
			expect.deepEqual({ Brand.readyIn(c, 100) }, { 0, COOLDOWN })
		end)
		expect.deepEqual({ Brand.readyIn(Instance.new("Model"), 100) }, { 0, 0 })
	end)

	-- Enough of a rig for Brand.step's press: on the ground, not stunned.
	local function pressRig(key: string)
		local action = { held = true }
		function action.GetState(self)
			return self.held
		end
		return {
			character = carrying(key),
			humanoid = {
				AutoRotate = true,
				GetState = function()
					return Enum.HumanoidStateType.Running
				end,
			},
			root = { CFrame = CFrame.new(), Size = Vector3.new(2, 2, 1) },
			brandAction = action,
		}
	end

	t.test("a press at high noon does nothing; the same press at 9:00 starts the Brand", function()
		atHour(12.5, function()
			local rig = pressRig("DustDevil")
			expect.equal(Brand.step(rig, 100, false), nil)
			expect.equal(rig.character:GetAttribute("BrandStart"), nil)
		end)
		atHour(9, function()
			-- Brand.start stops at its raycast for the ground (this runner has
			-- none), after it has written the start.
			local rig = pressRig("DustDevil")
			pcall(Brand.step, rig, 100, false)
			expect.equal(rig.character:GetAttribute("BrandStart"), 100)
		end)
	end)

	t.test("starting a use banks what fighting had earned, so the next cooldown starts from zero charge", function()
		atHour(9, function()
			local rig = pressRig("DustDevil")
			local c = rig.character
			c:SetAttribute("BrandEarned", 40)
			pcall(Brand.start, rig, 100) -- stops at the raycast, after the charge is banked
			expect.equal(c:GetAttribute("BrandStart"), 100)
			expect.equal(c:GetAttribute("BrandSpentAt"), 40)
			expect.equal(Brand.charge(c), 0)
			-- Nothing earned: nothing written.
			local quiet = pressRig("DustDevil")
			pcall(Brand.start, quiet, 100)
			expect.equal(quiet.character:GetAttribute("BrandSpentAt"), nil)
		end)
	end)
end
