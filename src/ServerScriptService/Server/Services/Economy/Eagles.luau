--!strict
--[[
	Eagles (server)
	The paid currency free players also earn (design p6): saved, earned through
	play, bought in packs, spent at the Eagle shop. Changed only here.

	Architecture: economy and monetization.
	Flow: Experience, StoryFacts, Purchases (packs), other systems (earn) ->
	Eagles -> Saves; Eagles.onChanged -> Wallet (the Money chip), EconomyLog

	The save section "eagles" keeps earned and bought Eagles apart (rules in
	Shared/Economy/EagleBalance, numbers in Tables/Eagles); the player sees one
	total. Spending takes bought Eagles first. Eagles are never items, so
	nothing can trade them.

	Paid random items (Brand rolls) pass `random = true` to charge: where
	PolicyService restricts paid random items they spend earned Eagles only. A
	player whose policy hasn't been read (or can't be) counts as restricted.

	Free income, settled against what the save says was paid, so it lands once
	even across a crash or a save from before Eagles existed (amounts in Tables/Eagles):
	  level-ups         each level reached, up to levelUps.toLevel (Experience.onLevelChanged)
	  story milestones  each fact marked `milestone` in Tables.Facts
	  everything else   Eagles.earn(player, source, amount?): daily jobs, the
	                    weekly bounty, legend hunts, mining caches, the season's
	                    free track (Tables.Eagles.earnings), called by those
	                    systems once they exist

	For other services (nil/false with "not loaded" until the save is in). None
	of them yields, so a caller's check and change can't be split:
	  Eagles.balance(player)                    -> number?   the one total
	  Eagles.randomRestricted(player)           -> boolean   rolls spend earned only
	  Eagles.canAfford(player, amount, random?) -> ok, error?
	  Eagles.charge(player, amount, why, random?) -> split?, error?   all or nothing;
	                                               keep the split for a refund
	  Eagles.refund(player, split)              put a charge back where it came from
	  Eagles.grantPack(player, pack)            -> ok, error?   Purchases' receipts only
	  Eagles.earn(player, source, amount?)      -> ok, error?
	  Eagles.onChanged(fn(player, total, delta, why))
	Errors: "not loaded", "bad amount", "not enough", "not enough earned",
	"full", "amount out of range", "fixed amount"
]]

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EagleBalance = require(ReplicatedStorage.Shared.Economy.EagleBalance)
local EagleIncome = require(ReplicatedStorage.Shared.Economy.EagleIncome)
local EaglesTable = require(ReplicatedStorage.Shared.Tables.Eagles)
local FactTable = require(ReplicatedStorage.Shared.Tables.Facts)
local Flows = require(ReplicatedStorage.Shared.Economy.Flows)

local Eagles = {}

Eagles.Needs = { "Saves", "Experience", "StoryFacts" }

local SECTION = "eagles"
local POLICY_TRIES = 5
local POLICY_RETRY_SECONDS = 10

local services -- every other service, by name (set in init)
local balances: { [Player]: EagleBalance.Data } = {} -- the save's own table, edited in place
local randomUnrestricted: { [Player]: boolean } = {} -- PolicyService said paid random items are allowed
local changedListeners: { (Player, number, number, string) -> () } = {}

local function changed(player: Player, delta: number, why: string)
	services.Saves.dirty(player)
	local total = EagleBalance.total(balances[player])
	for _, fn in changedListeners do
		task.spawn(fn, player, total, delta, why)
	end
end

local function credit(player: Player, amount: number, kind: EagleBalance.Kind, why: string): (boolean, string?)
	local data = balances[player]
	if data == nil then
		return false, "not loaded"
	end
	local ok, err = EagleBalance.add(data, amount, kind)
	if ok then
		changed(player, amount, why)
	end
	return ok, err
end

-- Pays every level reached since the last paid one; the watermark moves only with the payment.
local function settleLevels(player: Player)
	local data = balances[player]
	local level = services.Experience.level(player)
	if data == nil or level == nil then
		return
	end
	local owed, paidTo = EagleIncome.levelUps(data.paidToLevel, level)
	if owed <= 0 then
		return
	end
	local ok, err = credit(player, owed, "earned", Flows.LEVEL_UP)
	if not ok then
		warn(`[Eagles] {player.UserId} wasn't paid {owed} for levels to {paidTo}: {err}`)
		return
	end
	data.paidToLevel = paidTo
end

local function settleMilestones(player: Player)
	local data = balances[player]
	if data == nil then
		return
	end
	local function holds(name: string): boolean
		return services.StoryFacts.has(player, name) == true
	end
	for _, name in EagleIncome.milestonesOwed(data.milestones, holds, FactTable) do
		local ok, err = credit(player, EaglesTable.MILESTONE, "earned", Flows.story(name))
		if not ok then
			warn(`[Eagles] {player.UserId} wasn't paid for the milestone {name}: {err}`)
			return
		end
		data.milestones[name] = true
	end
end

-- Reads whether paid random items are restricted for this player; until it
-- answers (or if it never does) the player counts as restricted.
local function readPolicy(player: Player)
	for try = 1, POLICY_TRIES do
		local ok, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
		if player.Parent == nil then
			return -- left while Roblox answered
		end
		if ok and type(info) == "table" then
			randomUnrestricted[player] = info.ArePaidRandomItemsRestricted == false
			return
		end
		warn(`[Eagles] couldn't read {player.UserId}'s policy (try {try}): {info}`)
		task.wait(POLICY_RETRY_SECONDS)
	end
end

local function onLoaded(player: Player, save: any)
	local data, fixes = EagleBalance.repair(save[SECTION])
	save[SECTION] = data
	if #fixes > 0 then
		warn(`[Eagles] repaired {player.UserId}'s Eagles: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	balances[player] = data
	-- Experience and StoryFacts repair their sections first (Needs order), so
	-- what was earned before this save had Eagles is paid now.
	settleLevels(player)
	settleMilestones(player)
end

-- API ----------------------------------------------------------------------------

function Eagles.balance(player: Player): number?
	local data = balances[player]
	return data and EagleBalance.total(data)
end

function Eagles.randomRestricted(player: Player): boolean
	return randomUnrestricted[player] ~= true
end

-- Where PolicyService restricts paid random items, they spend earned Eagles only.
local function earnedOnly(player: Player, random: boolean?): boolean
	return random == true and Eagles.randomRestricted(player)
end

function Eagles.canAfford(player: Player, amount: number, random: boolean?): (boolean, string?)
	local data = balances[player]
	if data == nil then
		return false, "not loaded"
	end
	local split, err = EagleBalance.quote(data, amount, earnedOnly(player, random))
	return split ~= nil, err
end

function Eagles.charge(player: Player, amount: number, why: string, random: boolean?): (EagleBalance.Split?, string?)
	local data = balances[player]
	if data == nil then
		return nil, "not loaded"
	end
	local split, err = EagleBalance.spend(data, amount, earnedOnly(player, random))
	if split then
		changed(player, -amount, why)
	end
	return split, err
end

function Eagles.refund(player: Player, split: EagleBalance.Split)
	local data = balances[player]
	if data == nil then
		warn(`[Eagles] couldn't refund {player.UserId}: they left`) -- a charge and its refund share a frame, so this shouldn't happen
		return
	end
	EagleBalance.refund(data, split)
	changed(player, split.earned + split.bought, Flows.REFUND)
end

-- Eagles that came with a Robux purchase: they count as bought.
function Eagles.grantBought(player: Player, amount: number, why: string): (boolean, string?)
	return credit(player, amount, "bought", why)
end

function Eagles.grantPack(player: Player, pack: string): (boolean, string?)
	local row = EaglesTable.packs[pack]
	assert(row ~= nil, `Eagles.grantPack: no pack '{pack}' in Tables.Eagles`)
	return Eagles.grantBought(player, row.eagles, Flows.pack(pack))
end

function Eagles.earn(player: Player, source: string, amount: number?): (boolean, string?)
	assert(EaglesTable.earnings[source] ~= nil, `Eagles.earn: no source '{source}' in Tables.Eagles.earnings`)
	local eagles, err = EagleIncome.earning(source, amount)
	if eagles == nil then
		return false, err
	end
	return credit(player, eagles, "earned", Flows.earn(source))
end

function Eagles.onChanged(fn: (Player, number, number, string) -> ())
	table.insert(changedListeners, fn)
end

-- Lifecycle ------------------------------------------------------------------------

function Eagles.init(registry)
	services = registry
	services.Saves.section(SECTION, EagleBalance.new)
	services.Experience.onLevelChanged(settleLevels)
	services.StoryFacts.onChanged(function(player, name)
		local fact = FactTable[name]
		if fact and fact.milestone then
			settleMilestones(player)
		end
	end)
end

function Eagles.start()
	services.Saves.onLoaded(onLoaded)
	Players.PlayerAdded:Connect(readPolicy)
	for _, player in Players:GetPlayers() do
		task.spawn(readPolicy, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		balances[player] = nil
		randomUnrestricted[player] = nil
	end)
end

return Eagles
