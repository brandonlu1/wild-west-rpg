--!strict
--[[
	Stables (server)
	The horses a player owns, kept at the stables between rides.

	Architecture: Horses and caravans.
	Flow: Vendors (Stables.Buy) -> Stables -> Saves

	Saved in the player's save (section "stable") as
	{ horses = { { serial, coat, got } } }, at most STALLS of them. A coat
	is a key of Shared.Mounts.Horse.COATS (Horse.coat falls back to Bay for
	one that has left the table, so nothing owned is ever dropped).

	For other services (nil with "not loaded" until the save is in):
	  Stables.free(player)              -> stalls left, nil until loaded
	  Stables.add(player, coat)         -> serial?, error?   "stable full", "unknown coat"
	  Stables.addBought(player, coat)   -> serial?, error?   a horse paid for with Robux:
	                                       lands even in a full stable ("unknown coat")
	  Stables.list(player)              -> { { serial, coat } } copies, oldest first
	  Stables.count(player)             -> horses owned (0 until loaded)
	  Stables.onChanged(fn(player))     a horse was added
	None of them yields.

	To build (the Horses feature):
	  [ ] Summon your own horse from this list; stable it again
	  [ ] Names, health, tack and cosmetics per horse
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)

local Stables = {}

Stables.Needs = { "Saves" }

local SECTION = "stable"
local STALLS = 6 -- the most horses one player keeps; keeps the save small

type OwnedHorse = { serial: string, coat: string, got: number }
type Data = { horses: { OwnedHorse } }

local services -- every other service, by name (set in init)
local stables: { [Player]: Data } = {} -- the save's own table, edited in place
local listeners: { (Player) -> () } = {}

local function newSerial(): string
	return (string.gsub(HttpService:GenerateGUID(false), "-", ""))
end

local function new(): Data
	return { horses = {} }
end

-- Makes loaded data sound without dropping a horse that can be kept.
local function repair(raw: any): (Data, { string })
	if type(raw) ~= "table" or type(raw.horses) ~= "table" then
		return new(), { "no horse list: an empty one" }
	end
	local fixes = {}
	local horses: { OwnedHorse } = {}
	for i, horse in raw.horses do
		if type(horse) ~= "table" or type(horse.coat) ~= "string" then
			table.insert(fixes, `entry {i} is not a horse: dropped`)
			continue
		end
		if type(horse.serial) ~= "string" or horse.serial == "" then
			horse.serial = newSerial()
			table.insert(fixes, `entry {i} had no serial: new one`)
		end
		if type(horse.got) ~= "number" then
			horse.got = 0
		end
		table.insert(horses, horse :: OwnedHorse)
	end
	raw.horses = horses
	return raw :: Data, fixes
end

local function onLoaded(player: Player, save: any)
	local data, fixes = repair(save[SECTION])
	save[SECTION] = data
	if #fixes > 0 then
		warn(`[Stables] repaired {player.UserId}'s stable: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	stables[player] = data
end

-- API ----------------------------------------------------------------------------

function Stables.free(player: Player): number?
	local data = stables[player]
	return if data then math.max(0, STALLS - #data.horses) else nil
end

local function put(player: Player, coat: string, stalls: number): (string?, string?)
	local data = stables[player]
	if data == nil then
		return nil, "not loaded"
	end
	if Horse.COATS[coat] == nil then
		return nil, "unknown coat"
	end
	if #data.horses >= stalls then
		return nil, "stable full"
	end
	local serial = newSerial()
	table.insert(data.horses, { serial = serial, coat = coat, got = os.time() })
	services.Saves.dirty(player)
	for _, fn in listeners do
		task.spawn(fn, player)
	end
	return serial, nil
end

function Stables.add(player: Player, coat: string): (string?, string?)
	return put(player, coat, STALLS)
end

-- Nothing frees a stall yet, so a paid horse can't be made to wait for one.
function Stables.addBought(player: Player, coat: string): (string?, string?)
	return put(player, coat, math.huge)
end

function Stables.count(player: Player): number
	local data = stables[player]
	return if data then #data.horses else 0
end

function Stables.list(player: Player): { { serial: string, coat: string } }
	local data = stables[player]
	local out = {}
	for _, horse in if data then data.horses else {} do
		table.insert(out, { serial = horse.serial, coat = horse.coat })
	end
	return out
end

function Stables.onChanged(fn: (Player) -> ())
	table.insert(listeners, fn)
end

-- Lifecycle ------------------------------------------------------------------------

function Stables.init(registry)
	services = registry
	services.Saves.section(SECTION, new)
end

function Stables.start()
	services.Saves.onLoaded(onLoaded)
	Players.PlayerRemoving:Connect(function(player)
		stables[player] = nil
	end)
end

return Stables
