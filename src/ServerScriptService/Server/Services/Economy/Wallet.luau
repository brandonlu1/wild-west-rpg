--!strict
--[[
	Wallet (server)
	A player's Dollars: saved, shown on the HUD, changed only here.

	Architecture: Money, shops and vendors.
	Flow: Vendors, Entities.onKilled -> Wallet -> Saves; Wallet, Eagles.onChanged
	-> UiBridge ("Money", and a gain chip for money earned)

	The purse lives in the player's save (Saves section "wallet") and its
	rules in Shared.Economy.Purse; amounts in Tables.Money. After every
	change to either currency the HUD's Money bit gets { dollars, eagles }
	(Eagles' one total), both halves at once because each push replaces the
	chip. Money earned (not a refund: Flows.isEarned) also shows as a gain
	chip by the purse (UiBridge.gain).

	Kills: every player credited with a creature's kill (Entities.onKilled)
	gets Income.killDollars for its level and reward tier, the same tier
	worth its XP uses (Tables.Experience.creatures). Practice targets and
	players never fire it.

	For other services (nil/false with "not loaded" until the save is in):
	  Wallet.balance(player)                 -> number?
	  Wallet.canTake(player, amount)         -> boolean  room in the purse
	  Wallet.pay(player, amount, why)        -> ok, error?   income
	  Wallet.charge(player, amount, why)     -> ok, error?   spending, all or nothing
	  Wallet.onChanged(fn(player, dollars, delta, why))   e.g. the economy log
	None of them yields, so a caller's check and change can't be split by
	another request (no double spending).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities) -- for its Kill type; the service comes from the registry
local ExperienceTable = require(ReplicatedStorage.Shared.Tables.Experience)
local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Income = require(ReplicatedStorage.Shared.Economy.Income)
local Purse = require(ReplicatedStorage.Shared.Economy.Purse)

local Wallet = {}

Wallet.Needs = { "Saves", "UiBridge", "Entities", "LiveConfig", "Eagles" }

local SECTION = "wallet"

local services -- every other service, by name (set in init)
local purses: { [Player]: Purse.Data } = {} -- the save's own table, edited in place
local pushing: { [Player]: boolean } = {} -- a Money push is already on its way
local changedListeners: { (Player, number, number, string) -> () } = {}
local unknownTiers: { [string]: boolean } = {} -- warned about once each

-- One Money push per player per resumption cycle, however many changes land in it.
local function pushSoon(player: Player)
	if pushing[player] then
		return
	end
	pushing[player] = true
	task.defer(function()
		pushing[player] = nil
		local purse = purses[player]
		if purse and player.Parent then
			services.UiBridge.set(player, "Money", { dollars = purse.dollars, eagles = services.Eagles.balance(player) })
		end
	end)
end

-- Money earned (not a charge given back) gets a chip by the purse.
local function showGain(player: Player, kind: "dollars" | "eagles", delta: number, why: string)
	if delta > 0 and Flows.isEarned(why) then
		services.UiBridge.gain(player, kind, delta)
	end
end

local function changed(player: Player, delta: number, why: string)
	local purse = purses[player]
	services.Saves.dirty(player)
	pushSoon(player)
	showGain(player, "dollars", delta, why)
	for _, fn in changedListeners do
		task.spawn(fn, player, purse.dollars, delta, why)
	end
end

local function onLoaded(player: Player, save: any)
	local purse, fixes = Purse.repair(save[SECTION])
	save[SECTION] = purse
	if #fixes > 0 then
		warn(`[Wallet] repaired {player.UserId}'s purse: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	purses[player] = purse
	pushSoon(player)
end

-- API ----------------------------------------------------------------------------

function Wallet.balance(player: Player): number?
	local purse = purses[player]
	return purse and purse.dollars
end

function Wallet.canTake(player: Player, amount: number): boolean
	local purse = purses[player]
	return purse ~= nil and Purse.canTake(purse, amount)
end

function Wallet.pay(player: Player, amount: number, why: string): (boolean, string?)
	local purse = purses[player]
	if purse == nil then
		return false, "not loaded"
	end
	local ok, err = Purse.add(purse, amount)
	if ok then
		changed(player, amount, why)
	end
	return ok, err
end

function Wallet.charge(player: Player, amount: number, why: string): (boolean, string?)
	local purse = purses[player]
	if purse == nil then
		return false, "not loaded"
	end
	local ok, err = Purse.spend(purse, amount)
	if ok then
		changed(player, -amount, why)
	end
	return ok, err
end

function Wallet.onChanged(fn: (Player, number, number, string) -> ())
	table.insert(changedListeners, fn)
end

local function onKilled(kill: Entities.Kill)
	local dollars = Income.killDollars(kill.level, ExperienceTable.creatures[kill.reward])
	if dollars == nil then
		local tier = tostring(kill.reward)
		if not unknownTiers[tier] then
			unknownTiers[tier] = true
			warn(`[Wallet] {kill.name} pays no dollars: no worth for reward tier '{tier}' in Tables.Experience`)
		end
		return
	end
	dollars = services.LiveConfig.scale("KillDollarsScale", dollars)
	if dollars <= 0 then
		return -- a live scale of 0 turns kill pay off
	end
	for _, player in kill.killers do
		local ok, err = Wallet.pay(player, dollars, Flows.KILL)
		if not ok then
			warn(`[Wallet] {player.Name} got no dollars for {kill.name}: {err}`)
		end
	end
end

-- Lifecycle ------------------------------------------------------------------------

function Wallet.init(registry)
	services = registry
	services.Saves.section(SECTION, Purse.new)
end

function Wallet.start()
	services.Saves.onLoaded(onLoaded)
	services.Entities.onKilled(onKilled)
	services.Eagles.onChanged(function(player: Player, _total: number, delta: number, why: string)
		pushSoon(player)
		showGain(player, "eagles", delta, why)
	end)
	Players.PlayerRemoving:Connect(function(player)
		purses[player] = nil
		pushing[player] = nil
	end)
end

return Wallet
