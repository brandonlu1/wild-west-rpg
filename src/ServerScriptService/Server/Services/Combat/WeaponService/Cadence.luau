--!strict
--[[
	Cadence: how fast one gun slot may shoot, as the server counts it (a
	private part of WeaponService). The simulation already paces the shots;
	this turns away a client that sends them faster.

	  a normal shot  no sooner than the rules' `gap` after the slot's last
	                 normal shot
	  a signature    its first shot opens a window of `seconds` (plus LATE);
	                 no more than `shots` shots inside it, and a new window no
	                 sooner than `cooldown` (less LATE) after the last opened

	allows() only looks; record() keeps a shot that was taken (its timing
	allowed it and the magazine paid for it), so a refused shot changes
	nothing.
]]

local Cadence = {}

Cadence.LATE = 0.5 -- seconds of network slack on a signature's window and cooldown

export type Rules = {
	gap: number, -- least seconds between two normal shots
	seconds: number, -- the signature's length
	shots: number, -- most shots one signature fires
	cooldown: number, -- seconds from one signature's start to the next
}

export type State = {
	lastShot: number?, -- the last normal shot
	signatureStarted: number?, -- the signature window last opened
	signatureShots: number, -- shots taken inside it
}

function Cadence.new(): State
	return { lastShot = nil, signatureStarted = nil, signatureShots = 0 }
end

local function inWindow(state: State, rules: Rules, now: number): boolean
	local started = state.signatureStarted
	return started ~= nil and now - started <= rules.seconds + Cadence.LATE
end

-- Whether a shot at `now` may go, and why not.
function Cadence.allows(state: State, rules: Rules, now: number, signature: boolean): (boolean, string?)
	if not signature then
		local last = state.lastShot
		if last ~= nil and now - last < rules.gap then
			return false, "too soon"
		end
		return true, nil
	end
	if inWindow(state, rules, now) then
		if state.signatureShots >= rules.shots then
			return false, "signature spent"
		end
		return true, nil
	end
	local started = state.signatureStarted
	if started ~= nil and now - started < rules.cooldown - Cadence.LATE then
		return false, "cooldown"
	end
	return true, nil
end

-- Keeps a shot that was taken at `now`.
function Cadence.record(state: State, rules: Rules, now: number, signature: boolean)
	if not signature then
		state.lastShot = now
		return
	end
	if not inWindow(state, rules, now) then
		state.signatureStarted = now
		state.signatureShots = 0
	end
	state.signatureShots += 1
end

return Cadence
