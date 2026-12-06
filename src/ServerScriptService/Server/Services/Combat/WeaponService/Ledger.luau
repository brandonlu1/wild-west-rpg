--!strict
--[[
	Ledger: the server's own count of a player's magazine, one per gun slot
	(a private part of WeaponService). The simulation (Shared.Movement Gun,
	LongGun) predicts the magazine on both sides; every shot the server takes
	is checked against this count instead, so a client can't fire more than
	a magazine holds, or shoot through a reload.

	It refills only when the server's own simulation ran a reload: its
	ReloadAt (or LongReloadAt) attribute starts one, and clearing it ends
	it, full if it had run its time and empty-handed if it was cut short (a
	swap, a stun). A shot may race the server's step at either end of a
	reload, so spend() allows LATE seconds of slack there.
]]

local Ledger = {}

Ledger.LATE = 0.5 -- seconds: a shot fired just before a reload began, or just after it ended, still counts
local STEP = 0.1 -- seconds: a reload the simulation ends this close to its full time ran its course

export type Mag = {
	rounds: number, -- left in the magazine
	reloadStart: number?, -- time() the server's simulation began the reload under way
}

function Ledger.new(holds: number): Mag
	return { rounds = holds, reloadStart = nil }
end

function Ledger.reloadStarted(mag: Mag, at: number)
	mag.reloadStart = at
end

-- The simulation cleared its reload at `now`: full if it ran `seconds`, else cut short.
function Ledger.reloadStopped(mag: Mag, now: number, seconds: number, holds: number)
	local start = mag.reloadStart
	if start ~= nil and now >= start + seconds - STEP then
		mag.rounds = holds
	end
	mag.reloadStart = nil
end

-- A shot at `now` that spends `cost` rounds. Returns whether the magazine
-- allows it, and why not.
function Ledger.spend(mag: Mag, now: number, cost: number, seconds: number, holds: number): (boolean, string?)
	local start = mag.reloadStart
	if start ~= nil and now >= start + seconds - Ledger.LATE then
		-- Done, though the server's step may not have said so yet.
		mag.rounds = holds
		mag.reloadStart = nil
		start = nil
	end
	if start ~= nil and now > start + Ledger.LATE then
		return false, "reloading"
	end
	if mag.rounds < cost then
		return false, "empty"
	end
	mag.rounds -= cost
	return true, nil
end

return Ledger
