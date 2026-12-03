--[[
	BrandController.TelegraphLineArt: what the Telegraph Line Legendary looks
	like (Tables.Brands TelegraphLine). Drawn in StyleKit.Morse: cyan electric
	dots and dashes running a frontier telegraph wire.

	On the clock the server works with (Movement.Brand.telegraphPoleAt,
	telegraphPulses), across the spot the shooter aimed at
	(Movement.Brand.target, telegraphPoles):
	  The poles    a shot to each side of the spot, and a telegraph pole
	               bursts up out of the dirt where each lands; the wire swings
	               up taut between them. For anyone near: the colour goes cold
	  The message  the line taps out the message (D-R-A-W): each dot a bead,
	               each dash a bar of cyan light running the wire, the glass on
	               the first pole lighting as it goes, the code printed on a
	               tape over the wire and each letter under it as it completes.
	               Whoever is under the wire as a pulse passes (Results
	               "brandTelegraph": who) is struck by a bolt off the wire and
	               flickers white
	  STOP         the wire flares white, "STOP" is stamped over it and on the
	               tape, the wire snaps in the middle and both halves whip down
	               throwing sparks, a bolt into everyone under it; the poles
	               sink back into the dirt

	TelegraphLineArt.update(dt, now, folder, users) runs every frame;
	TelegraphLineArt.onPulse(result) takes who each pulse caught.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local TelegraphLineArt = {}

local Morse = StyleKit.Morse
local Manga = StyleKit.Manga

local LOOK = {
	riseSeconds = 0.12, -- a pole bursting up
	swing = 0.25, -- the wire swinging up taut
	slack = 5, -- studs it sags as it swings up
	sag = 1.2,
	flicker = 0.12, -- seconds someone struck flickers
	flare = 2 / 60,
	snapSeconds = 0.8,
	sinkAt = 0.8, -- seconds after the snap the poles start down (the wire is down)
	sinkSeconds = 0.3,
	after = 0.9,
}

type User = { character: Model, owner: Instance }
type Caught = { started: number, pulse: number, models: { Model } }
type Flicker = { stopAt: number, handle: any }
type State = {
	started: number,
	character: Model,
	brand: any,
	a: Vector3?,
	b: Vector3?,
	poles: { any },
	planted: number,
	wire: any?,
	ticker: any?,
	tapped: number,
	caught: { [number]: { Model } },
	struck: { [number]: { [Model]: boolean } },
	flickers: { Flicker },
	snapped: boolean,
	snapZapped: boolean,
	snapAt: number,
	grade: any?,
	closed: boolean,
}

local states: { [Model]: State } = {}
local pending: { [Model]: { Caught } } = {}

local function rootOf(model: Model?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function alive(model: Model): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return humanoid == nil or humanoid.Health > 0
end

local function handOf(character: Model): Vector3?
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else nil
end

-- How far along the wire (0 at the first pole, 1 at the second) `position` is.
local function along(state: State, position: Vector3): number
	local a, b = state.a :: Vector3, state.b :: Vector3
	local span = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	if span.Magnitude < 1e-3 then
		return 0
	end
	return math.clamp(Vector3.new(position.X - a.X, 0, position.Z - a.Z):Dot(span.Unit) / span.Magnitude, 0, 1)
end

-- A bolt off the wire into `model`, which flickers white.
local function zap(state: State, model: Model, now: number, big: boolean)
	local root = rootOf(model)
	local wire = state.wire
	if root == nil or wire == nil then
		return
	end
	local from = wire.point(along(state, root.Position))
	Manga.bolt(from, root.Position, Morse.CYAN, if big then 0.4 else 0.22, if big then 0.18 else 0.12)
	Manga.sparks(root.Position, if big then 12 else 6, Morse.WHITE, 0.2)
	if big then
		LegendFx.burst(root.Position, 5, Morse.CYAN, Morse.WHITE, 0.35)
	end
	table.insert(state.flickers, { stopAt = now + LOOK.flicker, handle = StyleKit.silhouettes({ model }, Morse.WHITE, Morse.CYAN) })
end

local function closeScreen(state: State)
	if state.closed then
		return
	end
	state.closed = true
	if state.grade then
		state.grade.stop()
	end
	if state.ticker then
		state.ticker.close()
	end
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local up = Vector3.yAxis
	local list = pending[state.character]
	if list then
		for i = #list, 1, -1 do
			local c = list[i]
			if math.abs(c.started - state.started) < 0.5 then
				state.caught[c.pulse] = c.models
				table.remove(list, i)
			end
		end
		if #list == 0 then
			pending[state.character] = nil
		end
	end
	if state.a == nil then
		local target = Movement.Brand.target(state.character)
		if target == nil then
			return
		end
		local a, b = Movement.Brand.telegraphPoles(brand, target, Movement.Brand.aim(state.character))
		state.a = Vector3.new(a.X, LegendFx.groundY(a), a.Z)
		state.b = Vector3.new(b.X, LegendFx.groundY(b), b.Z)
	end
	local a, b = state.a :: Vector3, state.b :: Vector3
	local wireDir = b - a
	local height = brand.poleHeight or 10

	-- the poles
	while state.planted < 2 and elapsed >= Movement.Brand.telegraphPoleAt(brand, state.planted + 1) do
		state.planted += 1
		local base = if state.planted == 1 then a else b
		local hand = handOf(state.character) or base
		LegendFx.tracer(hand, base + up * 0.3, Morse.WHITE, 0.18, 0.07)
		LegendFx.puff(base + up, 5, Morse.DUST, 0.6)
		LegendFx.ring(base + up * 0.2, 9, Morse.CYAN, true, 0.35)
		local pole = Morse.pole(height)
		pole.place(base, wireDir, 0)
		table.insert(state.poles, { pole = pole, base = base, at = elapsed })
		if state.planted == 1 then
			local root = rootOf(state.character)
			if StyleKit.near((a + b) / 2, 110) or (root and StyleKit.near(root.Position)) then
				state.grade = StyleKit.grade(Morse.GRADE)
			end
		end
	end
	local sinkStart = state.snapAt + LOOK.sinkAt
	for _, p in state.poles do
		local rise = math.min(1, (elapsed - p.at) / LOOK.riseSeconds)
		rise = if rise < 1 then rise * 1.08 else 1 -- a little past, then settled
		if elapsed >= sinkStart then
			rise = 1 - math.min(1, (elapsed - sinkStart) / LOOK.sinkSeconds)
		end
		p.pole.place(p.base, wireDir, rise)
	end

	-- the wire
	if state.planted == 2 and state.wire == nil then
		local topA = state.poles[1].pole.top(a, wireDir)
		local topB = state.poles[2].pole.top(b, wireDir)
		state.wire = Morse.wire(topA, topB)
		state.ticker = Morse.ticker((topA + topB) / 2 + up * 6)
	end
	local wire = state.wire
	if wire == nil then
		return
	end
	if not state.snapped then
		local swing = math.min(1, (elapsed - Movement.Brand.telegraphPoleAt(brand, 2) - LOOK.riseSeconds) / LOOK.swing)
		wire.lay(LOOK.sag + (LOOK.slack - LOOK.sag) * (1 - math.max(0, swing)) ^ 2)
	end

	-- the message
	local pulses, snapAt = Movement.Brand.telegraphPulses(brand)
	local pulseSeconds = brand.pulseSeconds or 0.32
	local unit = brand.morseUnit or 0.075
	local message = string.upper(brand.message or "DRAW")
	while state.tapped < #pulses and elapsed >= pulses[state.tapped + 1].at do
		state.tapped += 1
		local pulse = pulses[state.tapped]
		Morse.pulse(wire, pulse.long, pulseSeconds)
		state.poles[1].pole.glow(true)
		if state.ticker then
			state.ticker.tap(pulse.long, pulse.letter > 0)
			if pulse.letter > 0 then
				state.ticker.letter(string.sub(message, pulse.letter, pulse.letter))
			end
		end
	end
	if state.tapped > 0 and not state.snapped then
		local last = pulses[state.tapped]
		local keyed = elapsed < last.at + (if last.long then 3 else 1) * unit
		state.poles[1].pole.glow(keyed)
		state.poles[2].pole.glow(elapsed < last.at + pulseSeconds and elapsed >= last.at + pulseSeconds * 0.85)
	end
	-- the jolts: each named foe as the pulse runs past them
	for n, models in state.caught do
		local pulse = pulses[n]
		if n == 0 or pulse == nil then
			continue
		end
		local head = (elapsed - pulse.at) / pulseSeconds
		local done = state.struck[n] or {}
		state.struck[n] = done
		for _, model in models do
			local root = rootOf(model)
			if not done[model] and root and head >= along(state, root.Position) then
				done[model] = true
				zap(state, model, now, false)
			end
		end
	end

	-- STOP
	if not state.snapped and elapsed >= snapAt + LOOK.flare then
		state.snapped = true
		local middle = wire.point(0.5)
		wire.flare(false)
		wire.snap(LOOK.snapSeconds)
		Manga.sparks(middle, 16, Morse.CYAN, 0.35)
		LegendFx.burst(middle, 6, Morse.CYAN, Morse.WHITE, 0.35)
		StyleKit.word(middle + up * 4, "STOP", 8, Morse.WHITE, Morse.DEEP, 0.8, Enum.Font.SpecialElite)
		if state.ticker then
			state.ticker.letter("  STOP")
		end
		for _, p in state.poles do
			p.pole.glow(false)
		end
		if state.grade then
			StyleKit.flash(Morse.WHITE, 2)
		end
	elseif not state.snapped and elapsed >= snapAt then
		wire.flare(true)
	end
	if state.snapped and not state.snapZapped and state.caught[0] then
		state.snapZapped = true
		for _, model in state.caught[0] do
			zap(state, model, now, true)
		end
	end
	if state.snapped and elapsed >= snapAt + 0.6 then
		closeScreen(state)
	end

	for i = #state.flickers, 1, -1 do
		local f = state.flickers[i]
		if now >= f.stopAt then
			f.handle.stop()
			table.remove(state.flickers, i)
		end
	end
end

local function finish(state: State)
	closeScreen(state)
	for _, f in state.flickers do
		f.handle.stop()
	end
	table.clear(state.flickers)
	if state.wire then
		state.wire.destroy()
	end
	for _, p in state.poles do
		p.pole.destroy()
	end
end

local function characterOf(result: any): Model?
	local shooter = if typeof(result.shooter) == "number" then Players:GetPlayerByUserId(result.shooter) else nil
	local character = shooter and shooter.Character
	if character == nil and typeof(result.model) == "Instance" and result.model:IsA("Model") then
		character = result.model
	end
	return character
end

function TelegraphLineArt.onPulse(result: any)
	if typeof(result) ~= "table" or typeof(result.pulse) ~= "number" or typeof(result.models) ~= "table" then
		return
	end
	local character = characterOf(result)
	if character == nil then
		return
	end
	local models: { Model } = {}
	for _, model in result.models do
		if typeof(model) == "Instance" and model:IsA("Model") then
			table.insert(models, model)
		end
	end
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.caught[result.pulse] = models
	else
		local list = pending[character] or {}
		table.insert(list, { started = started, pulse = result.pulse, models = models })
		pending[character] = list
	end
end

function TelegraphLineArt.update(_dt: number, now: number, _folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "telegraph" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand) + LOOK.after
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if live and state == nil and alive(character) then
			local _, snapAt = Movement.Brand.telegraphPulses(brand)
			state = {
				started = started :: number,
				character = character,
				brand = brand,
				a = nil,
				b = nil,
				poles = {},
				planted = 0,
				wire = nil,
				ticker = nil,
				tapped = 0,
				caught = {},
				struck = {},
				flickers = {},
				snapped = false,
				snapZapped = false,
				snapAt = snapAt,
				closed = false,
			}
			states[character] = state
		end
		if state then
			seen[character] = true
			step(state, now)
		end
	end
	for character, state in states do
		if not seen[character] then
			finish(state)
			states[character] = nil
		end
	end
	for character in pending do
		if character.Parent == nil then
			pending[character] = nil
		end
	end
end

return TelegraphLineArt
