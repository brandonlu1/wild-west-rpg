--!strict
--[[
	Wallet (server)
	A player's Dollars: saved, shown on the HUD, changed only here.

	Architecture: Money, shops and vendors.
	Flow: Vendors, kills -> Wallet -> Saves; Wallet -> UiBridge ("Money")

	The purse lives in the player's save (Saves section "wallet") and its
	rules in Shared.Economy.Purse; amounts in Tables.Money. After every
	change the HUD's Money bit gets { dollars } (the Eagles half comes with
	the Eagles feature; the chip hides a missing half).

	For other services (nil/false with "not loaded" until the save is in):
	  Wallet.balance(player)                 -> number?
	  Wallet.canTake(player, amount)         -> boolean  room in the purse
	  Wallet.pay(player, amount, why)        -> ok, error?   income
	  Wallet.charge(player, amount, why)     -> ok, error?   spending, all or nothing
	  Wallet.creditKill(player, level, rank) -> dollars paid (0 for none)
	  Wallet.onChanged(fn(player, dollars, delta, why))   e.g. the economy log
	None of them yields, so a caller's check and change can't be split by
	another request (no double spending).

	To build:
	  [ ] Pay creditKill from the Experience system's kill-credit listener
	      list (agreed 2026-12-06: whichever of the two lands second adds
	      the one-line subscription; no dollars for dummies or players)
	  [ ] Eagles (their own purse) and the economy log (Analytics feature)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Income = require(ReplicatedStorage.Shared.Economy.Income)
local Purse = require(ReplicatedStorage.Shared.Economy.Purse)

local Wallet = {}

Wallet.Needs = { "Saves", "UiBridge" }

local SECTION = "wallet"

local services -- every other service, by name (set in init)
local purses: { [Player]: Purse.Data } = {} -- the save's own table, edited in place
local pushing: { [Player]: boolean } = {} -- a Money push is already on its way
local changedListeners: { (Player, number, number, string) -> () } = {}
local unknownRanks: { [string]: boolean } = {} -- warned about once each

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
			services.UiBridge.set(player, "Money", { dollars = purse.dollars })
		end
	end)
end

local function changed(player: Player, delta: number, why: string)
	local purse = purses[player]
	services.Saves.dirty(player)
	pushSoon(player)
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

function Wallet.creditKill(player: Player, level: number, rank: string): number
	local dollars = Income.killDollars(level, rank)
	if dollars == nil then
		local label = tostring(rank)
		if not unknownRanks[label] then
			unknownRanks[label] = true
			warn(`[Wallet] no kill dollars for rank '{label}' (level {tostring(level)}): add it to Tables.Money.RANK_WORTH`)
		end
		return 0
	end
	if dollars < 1 then
		return 0
	end
	local ok = Wallet.pay(player, dollars, "kill")
	return if ok then dollars else 0
end

function Wallet.onChanged(fn: (Player, number, number, string) -> ())
	table.insert(changedListeners, fn)
end

-- Lifecycle ------------------------------------------------------------------------

function Wallet.init(registry)
	services = registry
	services.Saves.section(SECTION, Purse.new)
end

function Wallet.start()
	services.Saves.onLoaded(onLoaded)
	Players.PlayerRemoving:Connect(function(player)
		purses[player] = nil
		pushing[player] = nil
	end)
end

return Wallet
