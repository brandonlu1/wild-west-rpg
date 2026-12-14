--!strict
--[[
	SwingBar: the mining timing bar as both sides see it (T48). The server
	(Services/World/Mining) opens one per swinger and judges every swing with
	it; the device (MiningController) draws the same bar from the same numbers,
	so an honest player's verdict is what their screen showed.

	A bar is { startedAt, seed, share }: the server time it opened, a random
	seed that places the gold window for each swing, and the window's share of
	the bar (MiningSkills.window; Sure Swing widens it). Swings are numbered
	from 1 within a bar.

	  SwingBar.PERIOD, SWING_SECONDS          the needle's round trip; the fastest pace
	  SwingBar.SEEDS                          seeds are whole numbers in [0, SEEDS)
	  SwingBar.needle(startedAt, at)          the needle at server time `at` (0 left, 1 right)
	  SwingBar.window(seed, swing, share)     the gold window's left edge for that swing
	  SwingBar.isGood(bar, swing, at)         the needle was in that swing's window at `at`
	  SwingBar.allowance(ping)                how far back a press may be dated (ping: Player:GetNetworkPing())
	  SwingBar.pressAt(claimed, receivedAt, allowance, startedAt)  the time judged (claimed finite)
	  SwingBar.paced(lastPaceAt, paceAt)      at least SWING_SECONDS since the last press
	  SwingBar.paceAt(claimed, receivedAt, lastPaceAt)  the time the pace counts the press from;
	                                          nil if it may not count (too soon, not a time)
	  SwingBar.judge(bar, swing, claimed, receivedAt, ping, lastPaceAt)
	                                          the server's verdict: (good, paceAt); paceAt is
	                                          nil when the press doesn't count at all

	Lag: the device sends the press's server time (workspace:GetServerTimeNow(),
	the clock it draws the needle with). The server keeps that time if it falls
	between the press's arrival and `allowance` before it, and otherwise moves
	it to the nearer end, so a modified device can't date a press to whenever
	the needle sat in the window. What this can't stop: a script that presses
	at the right moment, or that picks the best moment within the allowance.
]]

local SwingBar = {}

export type Bar = {
	startedAt: number,
	seed: number,
	share: number,
}

SwingBar.PERIOD = 1.3 -- seconds for the needle to cross the bar and come back
SwingBar.SWING_SECONDS = 0.75 -- the pick's hit lands 0.6 s into its clip
SwingBar.SEEDS = 2 ^ 32

-- A press reaches the server one way after it happened (the device's server clock
-- absorbs uneven routes); allowing a whole round trip leaves room for jitter.
SwingBar.LAG_SLACK = 0.1 -- a frame at each end plus the network's send batching
SwingBar.MIN_ALLOWANCE = 0.15
SwingBar.MAX_ALLOWANCE = 0.6 -- a padded ping buys no more than this; honest links up to ~1 s round trip fit
SwingBar.CLOCK_SLACK = 0.05 -- the device's estimate of the server clock may run this far ahead
SwingBar.PACE_SLACK = 0.05 -- the device paces with its own clock, which drifts from the server's

local TWO_PI = 2 * math.pi
local GOLDEN = 0x9E3779B9 -- spreads consecutive swings across the hash's input

-- a * b mod 2^32, split so no product passes 2^53 and every bit stays exact
local function mul32(a: number, b: number): number
	local low = b % 65536
	local high = (b - low) / 65536
	return (a * low + (a * high % 65536) * 65536) % SwingBar.SEEDS
end

-- lowbias32 (Chris Wellons): every input bit moves every output bit
local function mix(x: number): number
	x = bit32.bxor(x, bit32.rshift(x, 16))
	x = mul32(x, 0x7FEB352D)
	x = bit32.bxor(x, bit32.rshift(x, 15))
	x = mul32(x, 0x846CA68B)
	return bit32.bxor(x, bit32.rshift(x, 16))
end

local function finite(x: number): boolean
	return x == x and math.abs(x) ~= math.huge
end

function SwingBar.needle(startedAt: number, at: number): number
	return 0.5 - 0.5 * math.cos(TWO_PI * (at - startedAt) / SwingBar.PERIOD)
end

function SwingBar.window(seed: number, swing: number, share: number): number
	local unit = mix((seed + swing * GOLDEN) % SwingBar.SEEDS) / SwingBar.SEEDS
	return unit * (1 - share)
end

function SwingBar.isGood(bar: Bar, swing: number, at: number): boolean
	local needle = SwingBar.needle(bar.startedAt, at)
	local left = SwingBar.window(bar.seed, swing, bar.share)
	return needle >= left and needle <= left + bar.share
end

-- Roblox doesn't say whether GetNetworkPing is one way or a round trip, and DevForum
-- tests read it as one way, so it is doubled: right if one way, generous if not.
function SwingBar.allowance(ping: number): number
	local oneWay = if finite(ping) then ping else 0
	return math.clamp(2 * oneWay + SwingBar.LAG_SLACK, SwingBar.MIN_ALLOWANCE, SwingBar.MAX_ALLOWANCE)
end

-- The claimed time if it falls between `allowance` before the arrival and just after it;
-- otherwise the nearer end.
local function dated(claimed: number, receivedAt: number, allowance: number): number
	return math.clamp(claimed, receivedAt - allowance, receivedAt + SwingBar.CLOCK_SLACK)
end

function SwingBar.pressAt(claimed: number, receivedAt: number, allowance: number, startedAt: number): number
	return math.max(dated(claimed, receivedAt, allowance), startedAt)
end

function SwingBar.paced(lastPaceAt: number?, paceAt: number): boolean
	return lastPaceAt == nil or paceAt - lastPaceAt >= SwingBar.SWING_SECONDS - SwingBar.PACE_SLACK
end

-- Dated as far back as any ping may date a press, so a late packet costs an honest player the
-- next swing only after a spike past MAX_ALLOWANCE, and pacing gives a cheater nothing a padded
-- ping doesn't already.
function SwingBar.paceAt(claimed: number, receivedAt: number, lastPaceAt: number?): number?
	if not finite(claimed) then
		return nil
	end
	local paceAt = dated(claimed, receivedAt, SwingBar.MAX_ALLOWANCE)
	return if SwingBar.paced(lastPaceAt, paceAt) then paceAt else nil
end

function SwingBar.judge(bar: Bar, swing: number, claimed: number, receivedAt: number, ping: number, lastPaceAt: number?): (boolean, number?)
	local paceAt = SwingBar.paceAt(claimed, receivedAt, lastPaceAt)
	if paceAt == nil then
		return false, nil
	end
	local pressAt = SwingBar.pressAt(claimed, receivedAt, SwingBar.allowance(ping), bar.startedAt)
	return SwingBar.isGood(bar, swing, pressAt), paceAt
end

return SwingBar
