--!strict
--[[
	StarterPack (server)
	Gives the Starter Pack pass's contents (Tables.StarterPack), once ever.

	Architecture: economy and monetization.
	Flow: Purchases (a paid or gifted pass) -> StarterPack -> Inventory, Eagles,
	Wallet, Stables; StarterPack -> Saves, UiBridge

	Saved in the player's save (section "starterPack") as { given = { part ->
	true } }. Each part is marked in the same save its grant lands in, so both
	are kept or both lost and nothing is given twice. A part that can't land (a
	full purse, no room left for items) stays owed and is tried at the next
	delivery; the horse lands even in a full stable.

	For other services (doesn't yield):
	  StarterPack.deliver(player) -> ok, error?   "not loaded", or what is still owed
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Contents = require(ReplicatedStorage.Shared.Tables.StarterPack)

local StarterPack = {}

StarterPack.Needs = { "Saves", "UiBridge", "Inventory", "Eagles", "Wallet", "Stables" }

local SECTION = "starterPack"
local WHY = Flows.pack("StarterPack")

type Data = { given: { [string]: boolean } }
type Part = { key: string, give: (Player) -> (boolean, string?) }

local services -- every other service, by name (set in init)
local records: { [Player]: Data } = {} -- the save's own table, edited in place

local PARTS: { Part } = {
	{
		key = "eagles",
		give = function(player)
			return services.Eagles.grantBought(player, Contents.eagles, WHY)
		end,
	},
	{
		key = "dollars",
		give = function(player)
			return services.Wallet.pay(player, Contents.dollars, WHY)
		end,
	},
	{
		key = "horse",
		give = function(player)
			local serial, err = services.Stables.addBought(player, Contents.horseCoat)
			return serial ~= nil, err
		end,
	},
}
for _, item in Contents.outfit do
	table.insert(PARTS, {
		key = item,
		give = function(player)
			local result, err = services.Inventory.grant(player, item, 1, WHY)
			return result ~= nil, err
		end,
	})
end

local function new(): Data
	return { given = {} }
end

local function repair(raw: any): (Data, { string })
	if type(raw) ~= "table" or type(raw.given) ~= "table" then
		return new(), if raw == nil then {} else { "no record of what was given: a new one" }
	end
	local data = new()
	for key, given in raw.given do
		if type(key) == "string" and given == true then
			data.given[key] = true
		end
	end
	return data, {}
end

local function onLoaded(player: Player, save: any)
	local data, fixes = repair(save[SECTION])
	save[SECTION] = data
	if #fixes > 0 then
		warn(`[StarterPack] repaired {player.UserId}'s record: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	records[player] = data
end

-- Every system a part goes into has this player's data.
local function ready(player: Player): boolean
	return services.Eagles.balance(player) ~= nil
		and services.Wallet.balance(player) ~= nil
		and services.Stables.free(player) ~= nil -- nil until their stable is in
		and services.Inventory.roomFor(player, Contents.outfit[1]) ~= nil
end

-- API ----------------------------------------------------------------------------

function StarterPack.deliver(player: Player): (boolean, string?)
	local data = records[player]
	if data == nil or not ready(player) then
		return false, "not loaded"
	end
	local gave = false
	local owed = {}
	for _, part in PARTS do
		if not data.given[part.key] then
			local ok, err = part.give(player)
			if ok then
				data.given[part.key] = true
				gave = true
			else
				table.insert(owed, `{part.key}: {err}`)
			end
		end
	end
	if gave then
		services.Saves.dirty(player)
		local news = if #owed == 0 then "Your Starter Pack has arrived" else "Some of your Starter Pack is waiting for room: rejoin to get it"
		services.UiBridge.toast(player, news, "good")
	end
	if #owed > 0 then
		return false, table.concat(owed, "; ")
	end
	return true, nil
end

-- Lifecycle ------------------------------------------------------------------------

function StarterPack.init(registry)
	services = registry
	services.Saves.section(SECTION, new)
end

function StarterPack.start()
	services.Saves.onLoaded(onLoaded)
	Players.PlayerRemoving:Connect(function(player)
		records[player] = nil
	end)
end

return StarterPack
