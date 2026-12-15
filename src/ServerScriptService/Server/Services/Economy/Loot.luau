--!strict
--[[
	Loot (server)
	Creature drops, as the user designed them (2026-12-06): the tables are
	Shared/Tables/Drops, the rules Shared/Loot.

	Architecture: Gear, loot and inventory.
	Flow: Entities.onKilled -> Loot -> Inventory (the bag; overflow when full),
	UiBridge (the pick-up feed)

	Every player credited with a kill who dealt at least their creature's
	reward-tier share of the fight's health (every phase's; Realm of the
	Mad God's damage share)
	rolls its table for themselves: each entry on its own, so a kill can drop
	several things or nothing, and no one's roll takes from anyone else's.
	Drops go into the bag through Inventory.grant and wait in overflow when
	the bag is full. A drop that can't be delivered (overflow past its cap,
	Model.OVERFLOW_MOST) counts as a miss for bad-luck protection, which is
	kept per player in the save (section "loot").

	A drop lands in the bag (the Satchel) and shows as a row in the pick-up
	feed (UiBridge.pickup); nothing shows in the world yet.

	To build:
	  [ ] A drop's moment in the world (a pouch on the ground, a flash): an
	      ART task
	  [ ] Posse loot rules once Groups exists
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities) -- for its Kill type; the service comes from the registry
local Loot = require(ReplicatedStorage.Shared.Loot)

local LootService = {}

LootService.Needs = { "Entities", "Inventory", "Saves", "UiBridge" }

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
	local landed = {}
	for _, drop in Loot.roll(kill.type, rng, saved.misses) do
		local result, err = services.Inventory.grant(player, drop.item, drop.count, `loot:{kill.type}`)
		if result == nil then
			warn(`[Loot] {player.Name} missed {drop.count} {drop.item} from {kill.name}: {err}`)
		else
			landed[drop.item] = true
			services.UiBridge.pickup(player, drop.item, drop.count, result.overflowed)
		end
	end
	-- After delivery, so a drop that never arrived counts as a miss.
	if Loot.settle(saved.misses, kill.type, landed) then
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
