-- Tests for the tools (T43): Tables.Tools against Tables.Items, TestKit,
-- the clip library and the shops (design p5), and Shared.Tools.Rules.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Movement.Config)
	local Items = require(ReplicatedStorage.Shared.Tables.Items)
	local PropSpot = require(ReplicatedStorage.Shared.Util.PropSpot)
	local Rules = require(ReplicatedStorage.Shared.Tools.Rules)
	local Slots = require(ReplicatedStorage.Shared.Inventory.Slots)
	local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
	local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)
	local Vendors = require(ReplicatedStorage.Shared.Tables.Vendors)
	local expect = t.expect

	-- Design p5: where each launch tool is had, and its level (nil: any).
	local DESIGN = {
		Lasso = { quest = true, level = 8 },
		GoldPan = { shop = "GeneralStore" },
		Pick = { shop = "GeneralStore", level = 3 },
		Shovel = { shop = "GeneralStore" },
		Lantern = { shop = "GeneralStore" },
		Spyglass = { shop = "StageOffice", level = 5 },
		Lockpicks = { shop = "FenceCamp", level = 8 },
		BearTrap = { shop = "Trapper", level = 10 },
		FieldTonic = { shop = "Doctor" },
		CampKit = { shop = "GeneralStore", level = 6 },
		Saddlebags = { shop = "Saddler" },
	}

	local function sellRow(shop, key)
		for _, row in Vendors[shop].sells or {} do
			if row.item == key then
				return row
			end
		end
		return nil
	end

	t.test("every design p5 tool is a Tool item with a Tools row, and nothing else is", function()
		for key in DESIGN do
			expect.equal(Items[key] and Items[key].kind, "Tool")
			expect.truthy(ToolTable[key])
		end
		for key, def in Items do
			if def.kind == "Tool" then
				expect.truthy(DESIGN[key])
			end
		end
		for key in ToolTable do
			expect.truthy(DESIGN[key])
		end
	end)

	t.test("each tool is sold where the design says, at its level, or comes from a quest", function()
		for key, design in DESIGN do
			expect.equal(Items[key].level, design.level)
			if design.quest then
				for _, vendor in Vendors do
					for _, row in vendor.sells or {} do
						expect.truthy(row.item ~= key)
					end
				end
			else
				local row = sellRow(design.shop, key)
				expect.truthy(row)
				expect.equal(Vendors[design.shop].screen, "Shop")
			end
		end
	end)

	t.test("tools held in the hands wear in the Tool slot; saddlebags have none", function()
		expect.equal(Slots.info[Rules.SLOT].group, "tool")
		for key in ToolTable do
			local inHandsOrDrunk = Rules.holdable(key) or Rules.usedFromSlot(key)
			expect.equal(Items[key].slot, if inHandsOrDrunk then Rules.SLOT else nil)
		end
		expect.falsy(Rules.holdable("Saddlebags"))
	end)

	t.test("the tool wheel has a place each for every tool worn in the Tool slot, with words and an icon", function()
		local taken = {}
		local count = 0
		for key, def in ToolTable do
			expect.equal(`{key} {def.wheel ~= nil}`, `{key} {Items[key].slot == Rules.SLOT}`)
			if def.wheel then
				expect.equal(taken[def.wheel], nil)
				taken[def.wheel] = key
				count += 1
				expect.truthy(def.icon and def.blurb)
			end
		end
		for place = 1, count do
			expect.truthy(taken[place]) -- clockwise from the top with no gaps
		end
	end)

	t.test("every prop and clip a tool names exists, and the clips are uploaded", function()
		local checked = 0
		for _, def in ToolTable do
			if def.prop then
				expect.truthy(TestKit.props[def.prop])
				expect.truthy(def.hold ~= nil and (string.match(def.hold, "^[RL]$") or string.match(def.hold, "^[RL]@")))
			end
			local clipNames = {}
			if def.holdClip then
				table.insert(clipNames, def.holdClip)
			end
			if def.useClip then
				table.insert(clipNames, def.useClip)
			end
			for _, clipName in clipNames do
				local clip = (TestKit.clips :: any)[clipName]
				expect.truthy(clip)
				expect.truthy(Config.Library[clip.key] and Config.Library[clip.key].id)
				checked += 1
			end
			expect.truthy(def.use ~= nil or def.later ~= nil)
		end
		expect.equal(checked, 5) -- the lantern's and spyglass's holds, the drink, the pitch and the set
	end)

	t.test("every spot a tool uses is one the game can place: a hand, hidden, or a placed tool's", function()
		local function handOrHidden(where)
			return where == "hide" or string.match(where, "^[RL]$") ~= nil or string.match(where, "^[RL]@[-%d.,]+$") ~= nil
		end
		local spots = 0
		for _, def in ToolTable do
			if def.hold then
				expect.truthy(handOrHidden(def.hold))
				spots += 1
			end
			local clip = def.useClip and (TestKit.clips :: any)[def.useClip]
			for _, entry in if clip then clip.props else {} do
				for _, key in entry[2] do
					local setDown = def.use == "place" -- on the back until unslung, then on the ground
						and (key[2] == "stow" or PropSpot.ground(key[2]) ~= nil)
					expect.truthy(handOrHidden(key[2]) or setDown)
					spots += 1
				end
			end
		end
		expect.truthy(spots > 10)
	end)

	t.test("PropSpot reads a timeline and its numbers as the review reel spells them", function()
		local timeline = { { 0, "hide" }, { 0.5, "R" }, { 1, "L@0,1,2,0,90,0" } }
		expect.equal(PropSpot.whereAt(timeline, -1), "hide")
		expect.equal(PropSpot.whereAt(timeline, 0.5), "R")
		expect.equal(PropSpot.whereAt(timeline, 3), "L@0,1,2,0,90,0")
		expect.deepEqual(PropSpot.numbers("0,1.5,-2"), { 0, 1.5, -2 })
		local nobody = Instance.new("Model")
		expect.equal(PropSpot.onBody(nobody, "lantern", "hide"), nil)
		expect.equal(PropSpot.onBody(nobody, "lantern", "R"), nil) -- no hand
		expect.equal(PropSpot.onBody(nobody, "shovel", "ground:1,2,3,0"), nil)
	end)

	t.test("each use carries its numbers", function()
		for _, def in ToolTable do
			if def.use == "drink" then
				expect.truthy(def.useClip and def.heal and def.healSeconds and def.healAt)
				expect.truthy(def.healAt < Rules.useSeconds("FieldTonic"))
			elseif def.use == "light" then
				expect.truthy(def.light and def.light.range > 0 and def.light.brightness > 0)
			elseif def.use == "lens" then
				expect.truthy(def.lensFov and def.lensFov > 0 and def.lensFov < Config.BaseFov)
			elseif def.use == "place" then
				expect.truthy(def.useClip)
			end
		end
	end)

	t.test("the tool key holds, stows or uses by what is worn and held", function()
		expect.equal(Rules.press(nil, nil), nil)
		expect.equal(Rules.press("Lantern", nil), "hold")
		expect.equal(Rules.press("Lantern", "Lantern"), "stow")
		expect.equal(Rules.press("FieldTonic", nil), "use")
		expect.equal(Rules.press("FieldTonic", "Pick"), "stow") -- the pick a vein took out goes away first
		expect.equal(Rules.press("FieldTonic", "FieldTonic"), nil) -- mid-drink
		expect.equal(Rules.press("Saddlebags", nil), nil)
		expect.equal(Rules.press("CampKit", nil), "use")
		expect.equal(Rules.press("BearTrap", "Pick"), "stow")
		expect.equal(Rules.press("BearTrap", "BearTrap"), nil) -- mid-set
	end)

	t.test("only tools with a prop are held; the tonic, camp kit and trap go from the slot", function()
		expect.truthy(Rules.holdable("Pick"))
		expect.falsy(Rules.holdable("FieldTonic"))
		expect.falsy(Rules.holdable("Saddlebags"))
		expect.falsy(Rules.holdable(nil))
		expect.truthy(Rules.usedFromSlot("FieldTonic"))
		expect.truthy(Rules.usedFromSlot("CampKit"))
		expect.truthy(Rules.usedFromSlot("BearTrap"))
		expect.falsy(Rules.holdable("BearTrap"))
		expect.falsy(Rules.usedFromSlot("Lantern"))
	end)

	t.test("a tonic heals its amount, more with Potent", function()
		local base = ToolTable.FieldTonic.heal
		expect.equal(Rules.healing("FieldTonic", 0), base)
		expect.equal(Rules.healing("FieldTonic", 0.3), base * 1.3)
		expect.equal(Rules.healing("FieldTonic", -1), base)
		expect.equal(Rules.healing("Lantern", 0.3), 0)
	end)

	t.test("hands free means neither gun is out", function()
		local character = Instance.new("Model")
		expect.truthy(Rules.handsFree(character))
		character:SetAttribute("Armed", true)
		expect.falsy(Rules.handsFree(character))
		character:SetAttribute("Armed", nil)
		character:SetAttribute("LongOut", true)
		expect.truthy(Rules.handsFree(character)) -- no long gun carried: LongGun.isOut
		character:SetAttribute("LongGun", "TrailbossRepeater")
		expect.falsy(Rules.handsFree(character))
	end)

	t.test("a held tool's prop sits at its hold; a drink plays its clip's props, then none", function()
		expect.deepEqual(Rules.props("Lantern", 10), { lantern = "R" })
		local early = Rules.props("FieldTonic", 0.2)
		expect.equal(early.tonic, "R")
		expect.equal(early.tonic_swig, "hide")
		expect.equal(Rules.props("FieldTonic", 0.6).tonic_swig, "R")
		expect.equal(Rules.props("FieldTonic", 0.05).tonic, "hide") -- before the first key
		local clip = (TestKit.clips :: any).DrinkTonic
		for _, at in { 0, 0.3, 0.5, 1.2, 2 } do -- the precomputed moments match the clip's timelines
			local spots = Rules.props("FieldTonic", at)
			for _, entry in clip.props do
				expect.equal(spots[entry[1]], PropSpot.whereAt(entry[2], at))
			end
		end
		expect.deepEqual(Rules.props("FieldTonic", Rules.useSeconds("FieldTonic") + 0.1), {})
		expect.deepEqual(Rules.props("FieldTonic", -0.5), {})
		expect.deepEqual(Rules.props(nil, 1), {})
		expect.deepEqual(Rules.props("Saddlebags", 1), {})
	end)
end
