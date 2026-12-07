--!strict
--[[
	Loot (server)
	Creature drops, as the user designed them (2026-12-06): the tables are
	Shared/Tables/Drops, the rules Shared/Loot.

	Architecture: Gear, loot and inventory.
	Flow: Entities.onKilled -> Loot -> Inventory (the bag; overflow when full)

	Every player credited with a kill who dealt at least their creature's
	reward-tier share of the fight's health (every phase's; Realm of the
	Mad God's damage share)
	rolls its table for themselves: each entry on its own, so a kill can drop
	several things or nothing, and no one's roll takes from anyone else's.
	Drops go into the bag through Inventory.grant and wait in overflow when
	the bag is full. Only past overflow's own cap (Model.OVERFLOW_MOST
	entries) is a drop refused, and then it counts as a miss for bad-luck
	protection, which is kept per player in the save (section "loot").

	Nothing shows in the world yet: a drop lands in the bag (the Satchel).

	To build:
	  [ ] A drop's moment on screen (a pouch on the ground, a flash): an ART
	      task once the UI style is set
	  [ ] Posse loot rules once Groups exists
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities) -- for its Kill type; the service comes from the registry
local Loot = require(ReplicatedStorage.Shared.Loot)

local LootService = {}

LootService.Needs = { "Entities", "Inventory", "Saves" }

local SECTION = "loot"

local services -- every other service, by name (set in init)
local rng = Random.new()

local function onLoaded(player: Player, save: any)
	local saved, fixes = Loot.repair(save[SECTION])
	save[SECTION] = saved
	if #fixes > 0 then
		warn(`[Loot] repaired {player.UserId}'s loot section: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
end

-- One eligible player's own rolls for `kill`, into their bag.
local function payOut(player: Player, kill: Entities.Kill)
	local save = services.Saves.get(player)
	if save == nil then
		warn(`[Loot] {player.Name} got no loot from {kill.name}: their save isn't loaded`)
		return
	end
	local saved: Loot.Saved = save[SECTION]
	if type(saved) ~= "table" or type(saved.misses) ~= "table" then
		saved = Loot.repair(saved) -- its repair on load didn't run
		save[SECTION] = saved
	end
	local before = table.clone(saved.misses)
	local drops, pityChanged = Loot.roll(kill.type, rng, saved.misses)
	for _, drop in drops do
		local result, err = services.Inventory.grant(player, drop.item, drop.count, `loot:{kill.type}`)
		local refused = if result then result.refused else drop.count
		if refused > 0 then
			warn(`[Loot] {player.Name} missed {refused} {drop.item} from {kill.name}: {err or "overflow is full"}`)
			if Loot.isPity(kill.type, drop.item) then
				-- It never arrived: a miss, so its bad-luck protection isn't lost with it.
				local key = Loot.pityKey(kill.type, drop.item)
				saved.misses[key] = (before[key] or 0) + 1
				pityChanged = true
			end
		end
	end
	if pityChanged then
		services.Saves.dirty(player)
	end
end

local function onKilled(kill: Entities.Kill)
	for _, player in Loot.winners(kill) do
		-- One player's failure mustn't cost the others their loot.
		local ok, err = pcall(payOut, player, kill)
		if not ok then
			warn(`[Loot] {player.Name}'s loot from {kill.name} failed: {err}`)
		end
	end
end

function LootService.init(registry)
	services = registry
	services.Saves.section(SECTION, function()
		return { misses = {} }
	end)
end

function LootService.start()
	services.Saves.onLoaded(onLoaded)
	services.Entities.onKilled(onKilled)
end

return LootService
