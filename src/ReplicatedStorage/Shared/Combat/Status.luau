--!strict
--[[
	Status: the rules of status effects (Shared/Tables/StatusEffects), apart
	from any clock or instance so they can be tested alone. The server's
	StatusEffects service keeps one State per player or creature and calls
	these with the time.

	An effect is on while its timer runs or anything holds it. A hold lasts
	as long as its cause, not a set time: a wolf hanging on a leg holds a
	Slow until it lets go (Server Npc/Canines).

	  - An application renews the timer to the longer of what is left and its
	    own duration, and adds its stacks up to maxStacks.
	  - Damage effects tick every `tick` seconds from when they start (the blow
	    that caused them already hurt): damage x stacks; a held one counts at
	    least 1 stack. A tick that came due before a change counts at the
	    stacks it had then.
	  - Slows don't add up: the strongest one still running (each on its own
	    timer) or held counts.
	  - An effect with `immunity` can't land again while its timer runs, nor
	    for `immunity` seconds after. Holds ignore immunity.
]]

local StatusEffects = require(script.Parent.Parent.Tables.StatusEffects)

local Status = {}

-- A tick due this close past the timer's end still lands, so a 6-second
-- poison ticking every second deals 6 ticks however the clock rounds.
local EDGE = 1e-6

-- One timed application's slow: the share of speed it leaves, until when.
export type Slow = { share: number, ends: number }

export type Effect = {
	stacks: number, -- the timer's stacks
	ends: number, -- when the timer runs out (a hold can outlast it)
	slows: { Slow }, -- timed slows: none both weaker than and ending no later than another
	holds: { [string]: number }, -- who holds it on -> the share of speed they leave
	nextTick: number?, -- damage effects: when the next tick is due
}

export type State = {
	effects: { [string]: Effect },
	immuneUntil: { [string]: number },
	due: { [string]: number }, -- damage of ticks already due, for the next step to hand out
}

export type Options = {
	stacks: number?, -- default 1
	duration: number?, -- default the effect's own
	speed: number?, -- default the effect's own (a harder slow than usual)
}

-- One plate of the HUD's StatusEffects bit (Shared/Screens/Hud).
export type Line = { name: string, stacks: number, seconds: number? }

for kind, def in StatusEffects do
	assert(def.duration > 0 and def.maxStacks >= 1, `StatusEffects.{kind}: duration and maxStacks must be positive`)
	assert((def.tick == nil) == (def.damage == nil), `StatusEffects.{kind}: tick and damage go together`)
	assert(def.tick == nil or def.tick > 0, `StatusEffects.{kind}: tick must be positive`)
	assert(def.speed == nil or (def.speed >= 0 and def.speed <= 1), `StatusEffects.{kind}: speed is a share, 0 to 1`)
end

local function defOf(kind: string): StatusEffects.Def
	local def = StatusEffects[kind]
	if def == nil then
		error(`Status: no status effect '{kind}' (Shared/Tables/StatusEffects)`, 3)
	end
	return def
end

local function held(effect: Effect): boolean
	return next(effect.holds) ~= nil
end

local function isOn(effect: Effect, now: number): boolean
	return effect.ends > now or held(effect)
end

-- Stacks counting at `at`: the timer's while it runs, at least 1 while held.
local function stacksAt(effect: Effect, at: number): number
	local stacks = if effect.ends + EDGE >= at then effect.stacks else 0
	return if held(effect) then math.max(stacks, 1) else stacks
end

-- Adds the damage of every tick due by `now` to state.due, at the stacks
-- each had when it came due.
local function settle(state: State, kind: string, effect: Effect, now: number)
	local def = StatusEffects[kind]
	local every, damage, nextTick = def.tick, def.damage, effect.nextTick
	if every == nil or damage == nil or nextTick == nil then
		return
	end
	while nextTick <= now do
		local stacks = stacksAt(effect, nextTick)
		if stacks == 0 then
			break
		end
		state.due[kind] = (state.due[kind] or 0) + damage * stacks
		nextTick += every
	end
	effect.nextTick = nextTick
end

local function fresh(def: StatusEffects.Def, now: number): Effect
	return { stacks = 0, ends = now, slows = {}, holds = {}, nextTick = if def.tick then now + def.tick else nil }
end

-- The effect of `kind` with its due ticks settled, started afresh if it isn't on.
local function live(state: State, kind: string, def: StatusEffects.Def, now: number): Effect
	local effect = state.effects[kind]
	if effect then
		settle(state, kind, effect, now)
		if isOn(effect, now) then
			return effect
		end
	end
	effect = fresh(def, now)
	state.effects[kind] = effect
	return effect
end

-- Keeps only the slows that can still be the strongest one running.
local function addSlow(slows: { Slow }, share: number, ends: number, now: number)
	for i = #slows, 1, -1 do
		local slow = slows[i]
		if slow.ends <= now or (slow.share >= share and slow.ends <= ends) then
			table.remove(slows, i)
		elseif slow.share <= share and slow.ends >= ends then
			return -- already covered by one at least as strong and as long
		end
	end
	table.insert(slows, { share = share, ends = ends })
end

function Status.new(): State
	return { effects = {}, immuneUntil = {}, due = {} }
end

-- Puts `kind` on for its timer. Returns false while the target is immune.
function Status.apply(state: State, kind: string, now: number, options: Options?): boolean
	local def = defOf(kind)
	local stacks = options and options.stacks or 1
	local duration = options and options.duration or def.duration
	local speed = options and options.speed or def.speed
	assert(stacks >= 1 and stacks % 1 == 0, `Status.apply: stacks must be a whole number from 1 (got {stacks})`)
	assert(duration > 0, `Status.apply: duration must be positive (got {duration})`)
	assert(speed == nil or (speed >= 0 and speed <= 1), `Status.apply: speed is a share, 0 to 1 (got {speed})`)
	if (state.immuneUntil[kind] or -math.huge) > now then
		return false
	end
	local effect = live(state, kind, def, now)
	if effect.ends <= now then
		-- Only held until now: the timer starts afresh.
		effect.stacks = 0
	end
	effect.stacks = math.min(def.maxStacks, effect.stacks + stacks)
	effect.ends = math.max(effect.ends, now + duration)
	if speed then
		addSlow(effect.slows, speed, now + duration, now)
	end
	if def.immunity then
		state.immuneUntil[kind] = effect.ends + def.immunity
	end
	return true
end

-- Holds `kind` on for `holder` (any name unique to the cause) until
-- released, leaving `speed` of the target's speed. Returns whether anything
-- changed, so calling it again every frame costs nothing.
function Status.hold(state: State, kind: string, holder: string, now: number, speed: number?): boolean
	local def = defOf(kind)
	local share = speed or def.speed or 1
	assert(share >= 0 and share <= 1, `Status.hold: speed is a share, 0 to 1 (got {share})`)
	local effect = live(state, kind, def, now)
	if effect.holds[holder] == share then
		return false
	end
	effect.holds[holder] = share
	return true
end

-- Lets go of `holder`'s hold. Returns whether it held anything.
function Status.release(state: State, kind: string, holder: string, now: number): boolean
	local effect = state.effects[kind]
	if effect == nil or effect.holds[holder] == nil then
		return false
	end
	settle(state, kind, effect, now)
	effect.holds[holder] = nil
	if not isOn(effect, now) then
		state.effects[kind] = nil
	end
	return true
end

-- Takes `kind` off at once, timer and holds (a cure); ticks already due
-- still land. Returns whether it was on.
function Status.remove(state: State, kind: string, now: number): boolean
	defOf(kind)
	local effect = state.effects[kind]
	if effect == nil then
		return false
	end
	settle(state, kind, effect, now)
	state.effects[kind] = nil
	return true
end

-- Everything off, immunity and due ticks too (death, respawn).
function Status.clear(state: State)
	table.clear(state.effects)
	table.clear(state.immuneUntil)
	table.clear(state.due)
end

-- Moves the clock to `now`: the damage of the ticks due since the last
-- step, by effect (nil when none), and whether any effect wore off.
function Status.step(state: State, now: number): ({ [string]: number }?, boolean)
	local woreOff = false
	for kind, effect in state.effects do
		settle(state, kind, effect, now)
		if not isOn(effect, now) then
			state.effects[kind] = nil
			woreOff = true
			continue
		end
		local slows = effect.slows
		for i = #slows, 1, -1 do
			if slows[i].ends <= now then
				table.remove(slows, i)
			end
		end
	end
	for kind, untilTime in state.immuneUntil do
		if untilTime <= now then
			state.immuneUntil[kind] = nil
		end
	end
	if next(state.due) == nil then
		return nil, woreOff
	end
	local due = state.due
	state.due = {}
	return due, woreOff
end

function Status.isOn(state: State, kind: string, now: number): boolean
	local effect = state.effects[kind]
	return effect ~= nil and isOn(effect, now)
end

-- Nothing on, no immunity left to run out, no ticks waiting: the state can be dropped.
function Status.isIdle(state: State): boolean
	return next(state.effects) == nil and next(state.immuneUntil) == nil and next(state.due) == nil
end

-- The share of their speed the target keeps (1: not slowed, 0: rooted).
function Status.speedScale(state: State, now: number): number
	local scale = 1
	for _, effect in state.effects do
		for _, slow in effect.slows do
			if slow.ends > now then
				scale = math.min(scale, slow.share)
			end
		end
		for _, share in effect.holds do
			scale = math.min(scale, share)
		end
	end
	return scale
end

-- Whether an effect that stops the target (Stun) is on.
function Status.stunned(state: State, now: number): boolean
	for kind, effect in state.effects do
		if StatusEffects[kind].stops and isOn(effect, now) then
			return true
		end
	end
	return false
end

-- The HUD's plates, in the table's order: seconds left on the timer (whole,
-- rounded up), none while only held.
function Status.lines(state: State, now: number): { Line }
	local kinds = {}
	for kind, effect in state.effects do
		if isOn(effect, now) then
			table.insert(kinds, kind)
		end
	end
	table.sort(kinds, function(a, b)
		return StatusEffects[a].order < StatusEffects[b].order
	end)
	local lines: { Line } = {}
	for _, kind in kinds do
		local effect = state.effects[kind]
		table.insert(lines, {
			name = StatusEffects[kind].label,
			stacks = stacksAt(effect, now),
			seconds = if effect.ends > now then math.ceil(effect.ends - now) else nil,
		})
	end
	return lines
end

return Status
