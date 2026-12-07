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
	swap, a stun).

	A shot and the server's simulation may disagree by up to RACE seconds
	at either end of a reload: a shot fired just before the reload began
	still spends the old magazine, and one fired as it ends (before the
	server's step has said so) is taken on credit against the refill. Credit
	from a reload that is then cut short stays spent.

	A Shelf keeps each gun's magazine for one character's life, by gun key,
	so a gun swapped back in has the rounds it left with: swapping never
	skips a reload.
]]

local Ledger = {}

Ledger.RACE = 0.2 -- seconds a shot may race the server's simulation at a reload's start or end
local STEP = 0.1 -- seconds: a reload the simulation ends this close to its full time ran its course

export type Mag = {
	holds: number, -- rounds in a full magazine
	seconds: number, -- how long a reload takes
	rounds: number, -- left in the magazine
	reloadStart: number?, -- time() the server's simulation began the reload under way
	owed: number, -- rounds taken on credit against that reload's refill
}

export type Shelf = { [string]: Mag }

-- A full magazine of `holds` rounds that takes `seconds` to reload.
function Ledger.new(holds: number, seconds: number): Mag
	return { holds = holds, seconds = seconds, rounds = holds, reloadStart = nil, owed = 0 }
end

-- Gun `key`'s magazine on `shelf`: the one it was left with, else a new full one.
function Ledger.forGun(shelf: Shelf, key: string, holds: number, seconds: number): Mag
	local mag = shelf[key]
	if mag == nil then
		mag = Ledger.new(holds, seconds)
		shelf[key] = mag
	end
	return mag
end

function Ledger.reloadStarted(mag: Mag, at: number)
	mag.reloadStart = at
	mag.owed = 0
end

-- The simulation cleared its reload at `now`: full (less any credit) if it
-- ran its time, else cut short, with the credit still spent.
function Ledger.reloadStopped(mag: Mag, now: number)
	local start = mag.reloadStart
	if start ~= nil and now >= start + mag.seconds - STEP then
		mag.rounds = mag.holds - mag.owed
	else
		mag.rounds = math.max(0, mag.rounds - mag.owed)
	end
	mag.reloadStart = nil
	mag.owed = 0
end

-- A shot at `now` that spends `cost` rounds. Returns whether the magazine
-- allows it, and why not.
function Ledger.spend(mag: Mag, now: number, cost: number): (boolean, string?)
	local start = mag.reloadStart
	if start ~= nil and now > start + Ledger.RACE then
		if now < start + mag.seconds - Ledger.RACE then
			return false, "reloading"
		end
		-- The reload is ending; the server's step will say so in a moment.
		if mag.owed + cost > mag.holds then
			return false, "empty"
		end
		mag.owed += cost
		return true, nil
	end
	if mag.rounds < cost then
		return false, "empty"
	end
	mag.rounds -= cost
	return true, nil
end

return Ledger
