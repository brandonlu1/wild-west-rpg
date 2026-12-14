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
	  SwingBar.allowance(ping)                how far back a press may be dated (ping: round trip)
	  SwingBar.pressAt(claimed, receivedAt, allowance, startedAt)  the time judged, or nil
	  SwingBar.paced(lastPressAt, pressAt)    at least SWING_SECONDS since the last press
	  SwingBar.judge(bar, swing, claimed, receivedAt, ping, lastPressAt)
	                                          the server's verdict: (good, pressAt); pressAt is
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

-- The press reaches the server half a round trip after it happened (the device's
-- server clock absorbs uneven routes); the whole round trip leaves room for jitter.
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

function SwingBar.allowance(ping: number): number
	local roundTrip = if finite(ping) then ping else 0
	return math.clamp(roundTrip + SwingBar.LAG_SLACK, SwingBar.MIN_ALLOWANCE, SwingBar.MAX_ALLOWANCE)
end

function SwingBar.pressAt(claimed: number, receivedAt: number, allowance: number, startedAt: number): number?
	if not finite(claimed) then
		return nil
	end
	local kept = math.clamp(claimed, receivedAt - allowance, receivedAt + SwingBar.CLOCK_SLACK)
	return math.max(kept, startedAt)
end

function SwingBar.paced(lastPressAt: number?, pressAt: number): boolean
	return lastPressAt == nil or pressAt - lastPressAt >= SwingBar.SWING_SECONDS - SwingBar.PACE_SLACK
end

function SwingBar.judge(bar: Bar, swing: number, claimed: number, receivedAt: number, ping: number, lastPressAt: number?): (boolean, number?)
	local pressAt = SwingBar.pressAt(claimed, receivedAt, SwingBar.allowance(ping), bar.startedAt)
	if pressAt == nil or not SwingBar.paced(lastPressAt, pressAt) then
		return false, nil
	end
	return SwingBar.isGood(bar, swing, pressAt), pressAt
end

return SwingBar
