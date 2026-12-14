--!strict
--[[
	BrandRolls (server)
	Brand rolls and the Brand Seal (design p4, p6, p9): rolls paid in Eagles,
	roll tokens or a starsteel reroll, with every outcome's odds and the pity
	counters on the Brand roll screen before anyone pays. The rules are
	Shared/Brands/Rolls, the numbers Tables.BrandRolls, the prices the shop's
	rows (Tables.EagleShop). The counters and tokens are the save section
	"rolls"; the Brands themselves are OwnedBrands'.

	Architecture: progression and monetization (server side).
	Flow: UiBridge (Store, Brand roll and Brand Seal screens) -> BrandRolls ->
	Eagles or Inventory (payment), OwnedBrands (the Brand), Saves, Metrics

	Open or shut (Tables.BrandRolls.open): shut, nothing is on sale and no roll
	is taken; the screen still shows the odds and counters. In Studio, give
	Workspace the boolean attribute "DevBrandRolls" to try rolls while shut
	(rolls only: the Seal's screen opens from its Store row, listed once on sale).

	Eagles (rolls and the Seal) are confirmed first in the shop's popup, with
	their Robux cost. One roll, or ten, is then one step that can't yield:
	check, draw, pay, write the counters and Brands to the same save profile.
	A player who leaves, or a server that stops, keeps all of it or none. Where
	paid random items are restricted, Eagle rolls spend earned Eagles only
	(Eagles).

	  BrandRolls.isOpen()                    -> boolean
	  BrandRolls.grantTokens(player, count)  -> ok, error?   roll tokens (boss drops)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local EagleGoods = require(ReplicatedStorage.Shared.Economy.EagleGoods)
local EagleShopTable = require(ReplicatedStorage.Shared.Tables.EagleShop)
local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Odds = require(ReplicatedStorage.Shared.Economy.Odds)
local Rolls = require(ReplicatedStorage.Shared.Brands.Rolls)
local Table = require(ReplicatedStorage.Shared.Tables.BrandRolls)

local BrandRolls = {}

BrandRolls.Needs = { "Saves", "UiBridge", "Eagles", "EagleShop", "OwnedBrands", "Inventory", "Metrics" }

local SECTION = "rolls"
local SEALABLE = "Epic" -- the only rarity the Brand Seal sells (p6)
local ROLL_GAP_SECONDS = 1 -- a press sent twice pays once

local CLOSED = "Brand rolls open once the new Brand powers are ready."
local NOT_LOADED = "Still loading. Try again in a moment."

-- What a refusal from Eagles says under the buttons.
local MESSAGES: { [string]: string } = {
	["not loaded"] = NOT_LOADED,
	["not enough"] = "Not enough Eagles.",
	["not enough earned"] = "Here Brand rolls take only Eagles earned in play.",
}

-- One way to pay for rolls. `check` runs before anything is drawn and asks for
-- the full price; `take` then takes the price of the `paid` rolls (never 0).
type Way = {
	rolls: number,
	event: string?,
	item: EagleShopTable.Item?, -- paid in Eagles: its shop row
	check: (Player, Rolls.State) -> (boolean, string?),
	take: (Player, Rolls.State, number) -> (boolean, string?),
}

local services -- every other service, by name (set in init)
local rng = Random.new()
local lastRoll: { [Player]: number } = {}

local function random(): number
	return rng:NextNumber()
end

local function say(err: string?): string?
	return err and (MESSAGES[err] or err)
end

local function eagleWay(itemKey: string, rolls: number): Way
	local item = assert(EagleGoods.find(itemKey), `BrandRolls: no '{itemKey}' in Tables.EagleShop`)
	return {
		rolls = rolls,
		item = item,
		check = function(player)
			local ok, err = services.Eagles.canAfford(player, item.eagles, item.random)
			return ok, say(err)
		end,
		take = function(player, _, paid)
			local price = math.floor(item.eagles * paid / rolls)
			local split, err = services.Eagles.charge(player, price, Flows.buy(item.key), item.random)
			return split ~= nil, say(err)
		end,
	}
end

local WAYS: { [string]: Way } = {
	["BrandRoll.Roll"] = eagleWay("BrandRoll", 1),
	["BrandRoll.Roll10"] = eagleWay("BrandRoll10", 10),
	["BrandRoll.UseToken"] = {
		rolls = 1,
		event = "BrandToken",
		check = function(_, state)
			if state.tokens < 1 then
				return false, "You have no roll tokens."
			end
			return true, nil
		end,
		take = function(_, state, paid)
			state.tokens -= paid
			return true, nil
		end,
	},
	["BrandRoll.Reroll"] = {
		rolls = 1,
		event = "BrandReroll",
		check = function(player)
			if services.Inventory.bagCount(player, Table.rerollItem) < Table.rerollCost then
				return false, `A starsteel reroll takes {Table.rerollCost} Starsteel Shards from your bag.`
			end
			return true, nil
		end,
		take = function(player)
			return services.Inventory.take(player, Table.rerollItem, Table.rerollCost, "brandReroll")
		end,
	},
}

local sealItem = assert(EagleGoods.find("BrandSeal"), "BrandRolls: no 'BrandSeal' in Tables.EagleShop")

-- The save's counters and what they own, once both are in.
local function loaded(player: Player): (Rolls.State?, Rolls.OwnedXp?)
	local save = services.Saves.get(player)
	local owned = services.OwnedBrands.ownedXp(player)
	if save == nil or owned == nil then
		return nil, nil
	end
	return save[SECTION], owned
end

-- Screens --------------------------------------------------------------------------

-- The Brand roll screen: the next roll's odds, so what is shown is what is bought.
local function rollData(player: Player, state: Rolls.State, owned: Rolls.OwnedXp): { [string]: any }
	local odds = {}
	for _, row in Rolls.odds(state) do
		local chance = Odds.percent(row.percent)
		if row.percent ~= row.usual then
			chance = `{chance} this roll (usually {Odds.percent(row.usual)})`
		end
		table.insert(odds, { rarity = row.rarity, chance = chance })
	end
	local brands = {}
	for _, row in Rolls.brandOdds(state, owned) do
		local name = if row.owned then `{row.name} (yours)` else row.name
		table.insert(brands, { name = name, rarity = row.rarity, chance = Odds.percent(row.percent) })
	end
	local current = Brands.entry(services.OwnedBrands.current(player))
	return {
		eagles = services.Eagles.balance(player) or 0,
		current = if current then `{current.name} ({current.rarity})` else "None yet",
		tokens = state.tokens,
		rerolls = services.Inventory.bagCount(player, Table.rerollItem) // Table.rerollCost,
		sinceLegendary = state.sinceLegendary,
		untilEpic = Rolls.untilEpic(state),
		odds = odds,
		brands = brands,
	}
end

local function sealData(player: Player, owned: Rolls.OwnedXp): { [string]: any }
	local epics = {}
	for _, key in Rolls.brandsOf(SEALABLE) do
		if owned[key] == nil then
			local entry = Brands.pool[key]
			table.insert(epics, { brand = key, name = entry.name, effect = entry.text })
		end
	end
	return { eagles = services.Eagles.balance(player) or 0, epics = epics }
end

local function openRollScreen(player: Player): (boolean, string?)
	local state, owned = loaded(player)
	if state == nil or owned == nil then
		return false, NOT_LOADED
	end
	services.UiBridge.open(player, "BrandRoll", rollData(player, state, owned))
	return true, nil
end

local function openSealScreen(player: Player): (boolean, string?)
	local _, owned = loaded(player)
	if owned == nil then
		return false, NOT_LOADED
	end
	services.UiBridge.open(player, "BrandSeal", sealData(player, owned))
	return true, nil
end

-- The reveal -----------------------------------------------------------------------

local function outranks(a: Rolls.Result, b: Rolls.Result): boolean
	local rankA = table.find(Rolls.RARITIES, a.rarity) :: number
	local rankB = table.find(Rolls.RARITIES, b.rarity) :: number
	if rankA ~= rankB then
		return rankA > rankB
	end
	return a.isNew and not b.isNew
end

local function outcome(result: Rolls.Result): string
	if result.isNew then
		return "new"
	elseif result.mastery then
		return `+{result.mastery} mastery`
	end
	return "already mastered, not charged"
end

local function summary(results: { Rolls.Result }): string
	local new, mastery, returned = {}, 0, 0
	for _, result in results do
		if result.isNew then
			table.insert(new, result.name)
		elseif result.mastery then
			mastery += 1
		else
			returned += 1
		end
	end
	local parts = { if #new > 0 then `new: {table.concat(new, ", ")}` else "nothing new" }
	if mastery > 0 then
		table.insert(parts, `mastery: {mastery}`)
	end
	if returned > 0 then
		table.insert(parts, `not charged: {returned}`)
	end
	return `{#results} rolls. {table.concat(parts, "; ")}`
end

local function showReveal(player: Player, name: string, rarity: string, note: string)
	services.UiBridge.open(player, "BrandReveal", { text = string.upper(name), sub = `{rarity} Brand: {note}` })
end

-- The title card names the best of them; a set of ten also gets a line about the rest.
local function reveal(player: Player, results: { Rolls.Result })
	local best = results[1]
	for _, result in results do
		if outranks(result, best) then
			best = result
		end
	end
	showReveal(player, best.name, best.rarity, outcome(best))
	if #results > 1 then
		services.UiBridge.toast(player, summary(results), "good")
	end
end

-- Rolling --------------------------------------------------------------------------

local function tally(player: Player, results: { Rolls.Result }, way: Way, paid: number)
	local counts: { [string]: number } = {}
	local returned = 0
	for _, result in results do
		counts[result.rarity] = (counts[result.rarity] or 0) + 1
		if result.pity then
			services.Metrics.custom(player, `BrandPity{result.pity}`)
		end
		if result.waited then
			services.Metrics.custom(player, "BrandLegendaryAfter", result.waited)
		end
		if result.returned then
			returned += 1
		end
	end
	for rarity, count in counts do
		services.Metrics.custom(player, `BrandRoll{rarity}`, count)
	end
	if returned > 0 then
		services.Metrics.custom(player, "BrandRollReturned", returned)
	end
	if way.event and paid > 0 then
		services.Metrics.custom(player, way.event)
	end
end

local function commit(player: Player, state: Rolls.State, after: Rolls.State, results: { Rolls.Result })
	state.rolls = after.rolls
	state.sinceLegendary = after.sinceLegendary
	for _, result in results do
		-- Can't fail: the save is in and nothing has yielded since it was checked.
		if result.isNew then
			assert(services.OwnedBrands.grant(player, result.key))
		elseif result.mastery then
			assert(services.OwnedBrands.addRepeatMastery(player, result.key, result.mastery))
		end
	end
	services.Saves.dirty(player)
end

-- What must hold before rolls are offered, and again before they're drawn.
local function check(player: Player, way: Way): (Rolls.State?, Rolls.OwnedXp?, string?)
	if not BrandRolls.isOpen() then
		return nil, nil, CLOSED
	end
	local state, owned = loaded(player)
	if state == nil or owned == nil then
		return nil, nil, NOT_LOADED
	end
	local ok, refusal = way.check(player, state)
	if not ok then
		return nil, nil, refusal
	end
	return state, owned, nil
end

local function roll(player: Player, way: Way): (boolean, string?)
	local now = os.clock()
	if now - (lastRoll[player] or -math.huge) < ROLL_GAP_SECONDS then
		return false, "One roll at a time."
	end
	local state, owned, refusal = check(player, way)
	if state == nil or owned == nil then
		return false, refusal
	end
	local results, after = Rolls.draw(state, owned, way.rolls, random)
	local paid = 0
	for _, result in results do
		if not result.returned then
			paid += 1
		end
	end
	if paid > 0 then
		local ok
		ok, refusal = way.take(player, state, paid)
		if not ok then
			return false, refusal
		end
	end
	lastRoll[player] = now
	commit(player, state, after, results)
	tally(player, results, way, paid)
	reveal(player, results)
	local _, ownedNow = loaded(player)
	services.UiBridge.set(player, "BrandRoll", rollData(player, state, assert(ownedNow)))
	return true, nil
end

-- "Epic 98%, Legendary 2%": the rarities a roll can give.
local function chancesText(odds: { Rolls.Chance }): string
	local parts = {}
	for _, chance in odds do
		if chance.percent > 0 then
			table.insert(parts, `{chance.rarity} {Odds.percent(chance.percent)}`)
		end
	end
	return table.concat(parts, ", ")
end

-- The popup's name for what is bought, with the odds of every roll in it: a
-- single roll's own, or for a pack each guaranteed roll's and the rest's.
local function offerLabel(item: EagleShopTable.Item, rolls: number, state: Rolls.State, owned: Rolls.OwnedXp): string
	if rolls == 1 then
		local odds: { Rolls.Chance } = {}
		for _, row in Rolls.odds(state) do
			table.insert(odds, { rarity = row.rarity, percent = row.percent })
		end
		return `{item.name} ({chancesText(odds)})`
	end
	local parts = {}
	for _, guarantee in Rolls.packGuarantees(state, rolls) do
		local text = `roll {guarantee.roll}: {chancesText(guarantee.odds)}`
		if guarantee.ifLegendarySooner then
			text ..= `, or {chancesText(guarantee.ifLegendarySooner)} if a Legendary comes sooner`
		end
		table.insert(parts, text)
	end
	table.insert(parts, `other rolls: {chancesText(Rolls.usualOdds())}`)
	if Rolls.mayGiveNothing(owned, rolls) then
		table.insert(parts, "a free roll (nothing to give) before a guarantee moves it one roll later")
	end
	return `{item.name} ({table.concat(parts, "; ")})`
end

-- A press on the roll screen: tokens and shards roll at once, Eagles ask first.
local function press(player: Player, way: Way): (boolean, string?)
	local item = way.item
	if item == nil then
		return roll(player, way)
	end
	local state, owned, refusal = check(player, way)
	if state == nil or owned == nil then
		return false, refusal
	end
	local shown = offerLabel(item, way.rolls, state, owned)
	services.EagleShop.offer(player, shown, item.eagles, function()
		-- A roll since, even a free one, may have changed the odds the popup shows.
		local stateNow, ownedNow = loaded(player)
		if stateNow and ownedNow and offerLabel(item, way.rolls, stateNow, ownedNow) ~= shown then
			return false, "Your odds have changed. Press Roll again."
		end
		return roll(player, way)
	end)
	return true, nil
end

-- The Seal: the path that isn't random, so any Eagles buy it.
local function sealable(player: Player, key: any): (Brands.Entry?, string?)
	if not BrandRolls.isOpen() then
		return nil, CLOSED
	end
	local _, owned = loaded(player)
	if owned == nil then
		return nil, NOT_LOADED
	end
	local entry = Brands.entry(key)
	if entry == nil or entry.rarity ~= SEALABLE then
		return nil, `The Brand Seal takes an {SEALABLE} Brand.`
	end
	if owned[entry.key] ~= nil then
		return nil, "You already own that Brand."
	end
	local ok, err = services.Eagles.canAfford(player, sealItem.eagles, sealItem.random)
	if not ok then
		return nil, say(err)
	end
	return entry, nil
end

local function seal(player: Player, key: string): (boolean, string?)
	local entry, refusal = sealable(player, key)
	if entry == nil then
		return false, refusal
	end
	local split, err = services.Eagles.charge(player, sealItem.eagles, Flows.buy(sealItem.key), sealItem.random)
	if split == nil then
		return false, say(err)
	end
	assert(services.OwnedBrands.grant(player, entry.key))
	services.Metrics.custom(player, "BrandSeal")
	showReveal(player, entry.name, entry.rarity, "sealed")
	local _, owned = loaded(player)
	services.UiBridge.set(player, "BrandSeal", sealData(player, assert(owned)))
	return true, nil
end

local function offerSeal(player: Player, key: any): (boolean, string?)
	local entry, refusal = sealable(player, key)
	if entry == nil then
		return false, refusal
	end
	local brand = entry.key
	services.EagleShop.offer(player, `{sealItem.name}: {entry.name}`, sealItem.eagles, function()
		return seal(player, brand)
	end)
	return true, nil
end

-- API ------------------------------------------------------------------------------

function BrandRolls.isOpen(): boolean
	return Table.open or (RunService:IsStudio() and Workspace:GetAttribute("DevBrandRolls") == true)
end

function BrandRolls.grantTokens(player: Player, count: number): (boolean, string?)
	assert(count >= 1 and count % 1 == 0, `BrandRolls.grantTokens: bad count {count}`)
	local save = services.Saves.get(player)
	if save == nil then
		return false, "not loaded"
	end
	save[SECTION].tokens += count
	services.Saves.dirty(player)
	return true, nil
end

-- Lifecycle ------------------------------------------------------------------------

function BrandRolls.init(registry)
	services = registry
	services.Saves.section(SECTION, Rolls.fresh)
	services.Saves.onLoaded(function(player, save)
		local state, fixes = Rolls.repair(save[SECTION])
		save[SECTION] = state
		if #fixes > 0 then
			warn(`[BrandRolls] {player.UserId}'s rolls repaired: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
	end)
	-- The shop rows are on sale exactly when the table says open (EagleShop checks).
	if Table.open then
		services.EagleShop.opens("BrandRoll", openRollScreen)
		services.EagleShop.opens("BrandRoll10", openRollScreen)
		services.EagleShop.opens("BrandSeal", openSealScreen)
	end
end

function BrandRolls.start()
	services.UiBridge.on("Store.OpenBrandRoll", openRollScreen)
	for intent, way in WAYS do
		services.UiBridge.on(intent, function(player)
			return press(player, way)
		end)
	end
	services.UiBridge.on("BrandSeal.Buy", function(player, payload)
		return offerSeal(player, payload.brand)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastRoll[player] = nil
	end)
end

return BrandRolls
