--!strict
--[[
	OwnedBrands (server)
	The Brands a player owns (design p4, p6): saved in their own save section
	("brands"), one slot on Q and a second with the Second Brand Slot pass,
	mastery that levels through use and sets the Player's Power. It also
	decides which Brand each character carries. The rules are
	Shared/Brands/Owned and Shared/Brands/Mastery; the Brands and their
	numbers are Tables/Brands.

	Architecture: progression (server side).
	Flow: BrandService (Brand hits) -> OwnedBrands -> Saves;
	      UiBridge (Character.SwapBrands) -> OwnedBrands

	The character's "Brand" attribute (what Q uses, Shared/Movement/Brand),
	first match wins:
	  1. Studio only: Workspace's "DevBrand" attribute, if it names a playable Brand
	  2. a tester's pick (Tester.is: anyone in Studio, the game's owner live):
	     the weapon stand or the Legendary test panel (remote BrandPick);
	     kept until they leave
	  3. the playable Brand they own on Q (Owned.carried)
	  4. Brands.LOANER, not theirs, until the first-Brand quest and rolls are live
	  5. none: Q does nothing and the hotbar slot hides
	A Brand under way is never swapped out from under the character: the
	change waits for it to end.

	Power (Player attribute) is Mastery.power of the carried Brand's level
	when they own it, else 1.

	In Studio with saves offline (nothing is written), a tester's pick also
	grants the Brand, so mastery can be tried; it is gone when they leave.

	For other services (false, "not loaded" until the save is in):
	  OwnedBrands.grant(player, key)              -> ok, isNew | problem   a pool Brand joins (rolls, the Seal, quests)
	  OwnedBrands.equip(player, slot, key)        -> ok, problem?          an owned, playable Brand into a slot, outside a fight
	  OwnedBrands.swap(player)                    -> ok, problem?          the other slot onto Q, outside a fight
	  OwnedBrands.addMastery(player, key, xp)     a Brand's hit earned mastery (BrandService)
	  OwnedBrands.addRepeatMastery(player, key, xp) -> ok, problem?  a repeat roll's mastery
	                                              (not use, so the 2x pass doesn't double it)
	  OwnedBrands.ownedXp(player)                 -> { [key] = mastery xp }?  nil until loaded
	  OwnedBrands.current(player)                 -> key?  their own Brand on Q
	  OwnedBrands.devPick(player, key)            -> boolean               testers only: carry any playable Brand
	  OwnedBrands.setSecondSlot(player, owned)    the Second Brand Slot pass's hook (Purchases)
	  OwnedBrands.setMasteryBoost(player, owned)  the 2x Brand Mastery pass's hook (Purchases)

	To build:
	  [ ] Equip and swap buttons on the real Character screen (UI on hold; Character.SwapBrands works)
	  [ ] The first-Brand quest (Act 1, p3), then LOANER = nil
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Mastery = require(ReplicatedStorage.Shared.Brands.Mastery)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)
local Owned = require(ReplicatedStorage.Shared.Brands.Owned)
local Tester = require(ReplicatedStorage.Shared.Util.Tester)

local OwnedBrands = {}

OwnedBrands.Needs = { "Saves", "UiBridge", "DamageChain" }

local SECTION = "brands"
local MASTERY_BOOST = 2 -- the 2x Brand Mastery pass (design p6)
local EQUIP_RETRY = 0.25 -- seconds between looks while a Brand under way holds up a change

local services
local devPicks: { [Player]: string } = {}
local secondSlot: { [Player]: true } = {}
local boosted: { [Player]: true } = {}
local waitingToEquip: { [Player]: true } = {}

local function saveOf(player: Player): Owned.Save?
	local save = services.Saves.get(player)
	return save and save[SECTION]
end

local function openSlots(player: Player): number
	return if secondSlot[player] then Brands.SLOTS.withPass else Brands.SLOTS.base
end

-- Studio only: Workspace's "DevBrand" attribute, if it names a playable Brand.
local function devBrand(): string?
	if not RunService:IsStudio() then
		return nil
	end
	local key = Workspace:GetAttribute("DevBrand")
	return if Brands.get(key) then key :: string else nil
end

-- The Brand this player's character should carry (nil: none), and whether it is theirs.
local function carried(player: Player): (string?, boolean)
	local save = saveOf(player)
	local picked = devBrand() or devPicks[player]
	if picked then
		return picked, save ~= nil and save.owned[picked] ~= nil
	end
	local own = save and Owned.carried(save, openSlots(player))
	if own then
		return own, true
	end
	return Brands.LOANER, false
end

local function powerOf(player: Player): number
	local key, theirs = carried(player)
	local save = saveOf(player)
	if key and theirs and save then
		return Mastery.power((Mastery.levelOf(save.owned[key].xp)))
	end
	return 1
end

-- Is the last use still under way, by the Brand carried or by `key`? A
-- longer Brand swapped in just after a use would otherwise play its end again.
local function lastUseRunning(character: Model, key: string?): boolean
	local started = Movement.Brand.startedAt(character)
	if started == nil then
		return false
	end
	local now = time()
	local old, new = Movement.Brand.of(character), Brands.get(key)
	return (old ~= nil and now < started + Brands.seconds(old)) or (new ~= nil and now < started + Brands.seconds(new))
end

local function equipCharacter(player: Player)
	local character = player.Character
	if character == nil then
		return
	end
	local key = carried(player)
	if character:GetAttribute("Brand") == key then
		return
	end
	if lastUseRunning(character, key) then
		if not waitingToEquip[player] then
			waitingToEquip[player] = true
			task.delay(EQUIP_RETRY, function()
				waitingToEquip[player] = nil
				if player.Parent then
					equipCharacter(player)
				end
			end)
		end
		return
	end
	character:SetAttribute("Brand", key)
end

-- Everything that follows from the save and the picks: Power and the character's Brand.
local function publish(player: Player)
	local power = powerOf(player)
	if player:GetAttribute("Power") ~= power then
		player:SetAttribute("Power", power)
	end
	equipCharacter(player)
end

-- A swap or equip waits until the player has been out of a fight for a moment.
local function fightProblem(player: Player): string?
	if services.DamageChain.inFight(player) then
		return "not during a fight"
	end
	local character = player.Character
	if character and Movement.Brand.isActive(character, time()) then
		return "not while a Brand is under way"
	end
	return nil
end

-- Runs a rule on the save; on success the save is dirty and the result published.
local function edit(player: Player, fn: (Owned.Save) -> string?): (boolean, string?)
	local save = saveOf(player)
	if save == nil then
		return false, "not loaded"
	end
	local problem = fn(save)
	if problem then
		return false, problem
	end
	services.Saves.dirty(player)
	publish(player)
	return true
end

function OwnedBrands.grant(player: Player, key: string): (boolean, any)
	if Brands.entry(key) == nil then
		warn(`[OwnedBrands] grant: '{tostring(key)}' is not in the Brand pool`)
		return false, "no such Brand"
	end
	local isNew = false
	local ok, problem = edit(player, function(save)
		isNew = Owned.grant(save, key)
		return nil
	end)
	if not ok then
		return false, problem
	end
	return true, isNew
end

function OwnedBrands.equip(player: Player, slot: any, key: any): (boolean, string?)
	if type(slot) ~= "number" or type(key) ~= "string" then
		return false, "bad request"
	end
	local problem = fightProblem(player)
	if problem then
		return false, problem
	end
	return edit(player, function(save)
		return Owned.equip(save, slot, key, openSlots(player))
	end)
end

function OwnedBrands.swap(player: Player): (boolean, string?)
	local problem = fightProblem(player)
	if problem then
		return false, problem
	end
	return edit(player, function(save)
		return Owned.swap(save, openSlots(player))
	end)
end

-- Adds xp to a Brand they own; false when it isn't theirs or the save isn't in.
local function gain(player: Player, key: string, xp: number): boolean
	local save = saveOf(player)
	if save == nil then
		return false
	end
	local before, after = Owned.addXp(save, key, xp)
	if before == nil then
		return false
	end
	services.Saves.dirty(player)
	if after ~= before then
		publish(player)
	end
	return true
end

function OwnedBrands.addMastery(player: Player, key: string, xp: number)
	-- A loaner or a tester's pick they don't own earns nothing, which is fine.
	gain(player, key, xp * (if boosted[player] then MASTERY_BOOST else 1))
end

function OwnedBrands.addRepeatMastery(player: Player, key: string, xp: number): (boolean, string?)
	if not gain(player, key, xp) then
		return false, `{key} isn't theirs to master`
	end
	return true
end

function OwnedBrands.ownedXp(player: Player): { [string]: number }?
	local save = saveOf(player)
	if save == nil then
		return nil
	end
	local xp = {}
	for key, entry in save.owned do
		xp[key] = entry.xp
	end
	return xp
end

function OwnedBrands.current(player: Player): string?
	local save = saveOf(player)
	return if save then Owned.carried(save, openSlots(player)) else nil
end

function OwnedBrands.devPick(player: Player, key: any): boolean
	if Brands.get(key) == nil or not Tester.is(player) then
		return false
	end
	devPicks[player] = key
	-- Studio with nothing written: make it theirs for the session, so mastery can be tried.
	local save = saveOf(player)
	if RunService:IsStudio() and services.Saves.isOffline() and save then
		Owned.grant(save, key)
	end
	publish(player)
	return true
end

function OwnedBrands.setSecondSlot(player: Player, owned: boolean)
	secondSlot[player] = if owned then true else nil
	publish(player)
end

function OwnedBrands.setMasteryBoost(player: Player, owned: boolean)
	boosted[player] = if owned then true else nil
end

function OwnedBrands.init(registry)
	services = registry
	services.Saves.section(SECTION, Owned.fresh)
	services.Saves.onLoaded(function(player, save)
		local repaired, fixes = Owned.repair(save[SECTION])
		save[SECTION] = repaired
		if #fixes > 0 then
			warn(`[OwnedBrands] {player.UserId}'s Brands repaired: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
		publish(player)
	end)
	services.UiBridge.on("Character.SwapBrands", function(player)
		return OwnedBrands.swap(player)
	end)
end

function OwnedBrands.start()
	local function watch(player: Player)
		if player:GetAttribute("Power") == nil then
			player:SetAttribute("Power", 1)
		end
		player.CharacterAdded:Connect(function()
			equipCharacter(player)
		end)
		if player.Character then
			equipCharacter(player)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		devPicks[player] = nil
		secondSlot[player] = nil
		boosted[player] = nil
		waitingToEquip[player] = nil
	end)
	-- Changing DevBrand mid-play swaps every character's Brand (clearing it
	-- goes back to each player's own).
	Workspace:GetAttributeChangedSignal("DevBrand"):Connect(function()
		for _, player in Players:GetPlayers() do
			publish(player)
		end
	end)
	-- The Legendary test panel (Client LegendaryTester).
	Net.on("BrandPick", function(player: Player, key: any)
		OwnedBrands.devPick(player, key)
	end)
end

return OwnedBrands
