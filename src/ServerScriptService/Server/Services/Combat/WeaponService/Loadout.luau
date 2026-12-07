--!strict
--[[
	Loadout: the guns a player may fire, from what they wear, and how a
	change reaches their character (a private part of WeaponService).

	  resolve  the worn items (Inventory.worn) and the test rack's pick ->
	           { sidearm, long?, loaner }:
	    sidearm  the worn Sidearm's gun when it is a pistol (Movement.Gun.spec),
	             else Gun.STARTER: nobody is ever without a pistol
	    long     the test rack's loaner when there is one (loaner = true; the
	             rack lends only to testers, TestRack), else the worn
	             LongGun's gun when it is a long gun, else none
	  apply    puts a loadout on the character for the simulation ("Sidearm",
	           "LongGun", and "LongLoaner" while the long gun is a loaner) and
	           moves the server's magazines. A gun that changes while it is
	           out goes away at once (no clip: it is a swap), a reload of it
	           is cut short, and the gun coming in has the rounds it was left
	           with this life (full if new), so swapping never skips a reload.

	  take     the gate every shot goes through: the slot holds a gun, any
	           two shots of the player are MIN_GAP apart, the gun's timing
	           (Cadence; a pistol's signature is Burst Fire) and its
	           magazine (Ledger) allow it. Spends the rounds and records it.

	A Book is what the server counts for one character: per slot, the gun in
	it, each gun's magazine (Ledger) and the shot timing (Cadence).
	WeaponService opens a new one on every spawn.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Gun = require(ReplicatedStorage.Shared.Movement.Gun)
local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
local Config = require(ReplicatedStorage.Shared.Movement.Config)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local LongGun = require(ReplicatedStorage.Shared.Movement.LongGun)
local Magazine = require(ReplicatedStorage.Shared.Movement.Magazine)
local Cadence = require(script.Parent.Cadence)
local Ledger = require(script.Parent.Ledger)

local Loadout = {}

Loadout.MIN_GAP = 0.12 -- seconds: the least time between two shots from one player, either slot

export type Loadout = {
	sidearm: string, -- the pistol's key in Tables.Guns
	long: string?, -- the long gun's key, or nil for none
	loaner: boolean, -- the long gun is the test rack's, not owned
}

export type Slot = {
	gun: string?, -- the key of the gun in this slot (nil: none)
	shelf: Ledger.Shelf, -- each gun's magazine this life
	cadence: Cadence.State,
}

export type Book = {
	pistol: Slot,
	long: Slot,
	loaner: boolean,
	lastShot: number?, -- os.clock() of the last shot taken from either slot
}

-- The simulation's attributes for one slot (Shared.Movement Equip, Gun, LongGun).
type Keys = { gun: string, out: string, outAt: string, aiming: string, magazine: Magazine.Keys }

local PISTOL_KEYS: Keys = { gun = "Sidearm", out = "Armed", outAt = "ArmedAt", aiming = "Aiming", magazine = Magazine.PISTOL }
local LONG_KEYS: Keys = { gun = "LongGun", out = "LongOut", outAt = "LongAt", aiming = "LongAiming", magazine = Magazine.LONG }

-- The gun an item fires, or nil when it isn't a gun.
local function gunOf(itemKey: string?): string?
	local item = if itemKey then Items[itemKey] else nil
	return if item and item.kind == "Gun" then item.gun else nil
end

function Loadout.resolve(wornSidearm: string?, wornLong: string?, rackLong: any): Loadout
	local pistol = gunOf(wornSidearm)
	local sidearm = if Gun.spec(pistol) then pistol :: string else Gun.STARTER
	if LongGun.spec(rackLong) then
		return { sidearm = sidearm, long = rackLong :: string, loaner = true }
	end
	local long = gunOf(wornLong)
	return { sidearm = sidearm, long = if LongGun.spec(long) then long else nil, loaner = false }
end

local function newSlot(): Slot
	return { gun = nil, shelf = {}, cadence = Cadence.new() }
end

-- An empty book: no guns yet (apply puts them in).
function Loadout.newBook(): Book
	return { pistol = newSlot(), long = newSlot(), loaner = false, lastShot = nil }
end

-- The magazine of the gun in `slot`, or nil when the slot is empty.
function Loadout.magazine(slot: Slot): Ledger.Mag?
	local key = slot.gun
	if key == nil then
		return nil
	end
	local gun = Guns[key]
	return Ledger.forGun(slot.shelf, key, gun.holds, gun.reloadSeconds)
end

-- Puts gun `key` in `slot` (see the header). `now` is time(), the simulation's clock.
local function swap(character: Model, slot: Slot, keys: Keys, key: string?, now: number)
	if slot.gun == key then
		return
	end
	-- Settle by the ledger, not the attribute: a reload the simulation ended
	-- this frame has cleared it before the deferred follow (WeaponService) ran.
	local old = Loadout.magazine(slot)
	if old and old.reloadStart ~= nil then
		Ledger.reloadStopped(old, now)
	end
	character:SetAttribute(keys.magazine.reloadAt, nil)
	if character:GetAttribute(keys.out) == true then
		character:SetAttribute(keys.out, false)
		character:SetAttribute(keys.outAt, nil)
		character:SetAttribute(keys.aiming, false)
	end
	slot.gun = key
	local mag = Loadout.magazine(slot)
	-- The simulation reads a missing count as full.
	character:SetAttribute(keys.magazine.loaded, if mag and mag.rounds < mag.holds then mag.rounds else nil)
	character:SetAttribute(keys.gun, key)
end

function Loadout.apply(character: Model, book: Book, loadout: Loadout, now: number)
	swap(character, book.pistol, PISTOL_KEYS, loadout.sidearm, now)
	swap(character, book.long, LONG_KEYS, loadout.long, now)
	book.loaner = loadout.loaner
	character:SetAttribute("LongLoaner", if loadout.loaner then true else nil)
end

local rulesByGun: { [string]: Cadence.Rules } = {}

-- Gun `key`'s timing: a long gun's signature from its clips, a pistol's (Burst Fire) from Config.
function Loadout.rules(key: string): Cadence.Rules
	local rules = rulesByGun[key]
	if rules then
		return rules
	end
	local gap = Guns[key].minGap or Loadout.MIN_GAP
	local long = LongGun.spec(key)
	if long then
		rules = {
			gap = gap,
			seconds = long.signatureSeconds,
			shots = math.max(1, #long.signatureShots),
			cooldown = long.signatureCooldown,
		}
	else
		-- With two pistols each press fires two shots closer together than a gun's gap.
		if Config.Gun.secondShotAt then
			gap = Loadout.MIN_GAP
		end
		local burst = Config.BurstFire
		rules = { gap = gap, seconds = burst.seconds, shots = #burst.shotsAt, cooldown = burst.cooldown }
	end
	rulesByGun[key] = rules
	return rules
end

-- A shot from `slot` costing `cost` rounds at `now` (os.clock) and `simNow`
-- (time(), the simulation's clock). Takes it when allowed; returns whether.
function Loadout.take(book: Book, slot: Slot, cost: number, signature: boolean, now: number, simNow: number): boolean
	local key = slot.gun
	local mag = Loadout.magazine(slot)
	if key == nil or mag == nil then
		return false
	end
	if book.lastShot and now - book.lastShot < Loadout.MIN_GAP then
		return false
	end
	local rules = Loadout.rules(key)
	if not Cadence.allows(slot.cadence, rules, now, signature) or not Ledger.spend(mag, simNow, cost) then
		return false
	end
	Cadence.record(slot.cadence, rules, now, signature)
	book.lastShot = now
	return true
end

return Loadout
