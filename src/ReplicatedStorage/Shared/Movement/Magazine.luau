--!strict
--[[
	Magazine: the rules a gun's magazine follows inside the simulation,
	shared by the pistols (Gun) and the long gun (LongGun), each with its
	own attributes on the character (Magazine.PISTOL, Magazine.LONG):
	  loaded    rounds in the magazine (nil: full, as on spawn)
	  reloadAt  time() the reload under way began (nil when none)

	A reload fills the magazine once it has run its time; the gun going
	away (a swap) or a stun cuts it short with nothing loaded. A gun
	reloads on the press with rounds missing, or by itself when empty.
	WeaponService checks every shot against its own count (Ledger).
]]

local Magazine = {}

export type Keys = { loaded: string, reloadAt: string }

Magazine.PISTOL = { loaded = "Loaded", reloadAt = "ReloadAt" } :: Keys
Magazine.LONG = { loaded = "LongLoaded", reloadAt = "LongReloadAt" } :: Keys

-- Rounds in the magazine.
function Magazine.loaded(character: Model, keys: Keys, holds: number): number
	local loaded = character:GetAttribute(keys.loaded)
	return if type(loaded) == "number" then loaded else holds
end

function Magazine.set(character: Model, keys: Keys, rounds: number)
	character:SetAttribute(keys.loaded, rounds)
end

-- Ends a reload that has run `seconds` (full again) or cuts it short when
-- the gun can't `keep` reloading. Returns when the reload still under way
-- began, or nil.
function Magazine.settleReload(character: Model, keys: Keys, now: number, seconds: number, holds: number, keep: boolean): number?
	local at = character:GetAttribute(keys.reloadAt) :: number?
	if at == nil then
		return nil
	end
	if now - at >= seconds then
		character:SetAttribute(keys.loaded, holds)
	elseif keep then
		return at
	end
	character:SetAttribute(keys.reloadAt, nil)
	return nil
end

-- Whether to start a reload: pressed with rounds missing, or empty.
function Magazine.wantsReload(pressed: boolean, loaded: number, holds: number): boolean
	return (pressed and loaded < holds) or loaded <= 0
end

-- How many of `shots` shots, each spending `rounds`, a magazine of `loaded` pays for.
function Magazine.paidShots(loaded: number, shots: number, rounds: number): number
	return math.min(shots, math.floor(loaded / rounds))
end

-- A paid-shot count kept in `attribute`, never more than `shots` (all of them when unset).
function Magazine.shotsPaid(character: Model, attribute: string, shots: number): number
	local paid = character:GetAttribute(attribute)
	return if type(paid) == "number" then math.min(paid, shots) else shots
end

return Magazine
