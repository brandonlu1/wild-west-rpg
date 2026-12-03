--[[
	BrandController.HighNoonArt: what the High Noon Legendary looks like
	(Tables.Brands HighNoon). Drawn in StyleKit.Sunset, the spaghetti-western
	anime look (Trigun, Cowboy Bebop): a duel at sundown.

	On the clock the server works with (Movement.Brand.duelTollAt, duelShotAt):
	  Called out  (Results "brandDuel": who) a striped sun sinks behind the
	              foe, facing the shooter; a tumbleweed rolls between them.
	              For anyone near: an orange grade, letterbox bars, and the
	              two of them filled black with a sun-orange rim
	  Bells       a gold ring off the sun and a big 3, 2, 1 between them; a
	              heat shimmer along the ground
	  The draw    one white frame (a tint with flash reduction), then a gold
	              tracer and a burst on the foe; the colour, the bars and the
	              silhouettes snap back; the sun drops out of sight

	HighNoonArt.update(dt, now, folder, users) runs every frame;
	HighNoonArt.onDuel(result) takes who was called out.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local HighNoonArt = {}

local Sunset = StyleKit.Sunset

local LOOK = {
	sunRadius = 14,
	sunBehind = 30, -- studs past the foe
	gold = Color3.fromRGB(255, 206, 90),
	white = Color3.fromRGB(255, 252, 236),
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	shimmerEvery = 0.09,
	counts = { "3", "2", "1" },
}

type User = { character: Model, owner: Instance }
type Called = { started: number, target: Model?, point: Vector3 }
type State = {
	started: number,
	character: Model,
	brand: any,
	called: Called?,
	shown: boolean,
	tolled: number,
	shot: boolean,
	closed: boolean,
	shimmerAt: number,
	sun: any?,
	sunAt: Vector3?,
	facing: Vector3?,
	grade: any?,
	bars: any?,
	shapes: any?,
}

local states: { [Model]: State } = {}
local pending: { [Model]: Called } = {}

local function rootOf(model: Model?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function handOf(character: Model): Vector3?
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else nil
end

local function foePoint(called: Called): Vector3
	local root = rootOf(called.target)
	return if root then root.Position else called.point
end

-- Everything that shows once we know who was called out.
local function show(state: State, called: Called)
	state.shown = true
	local root = rootOf(state.character)
	if root == nil then
		return
	end
	local foe = foePoint(called)
	local flat = Vector3.new(foe.X - root.Position.X, 0, foe.Z - root.Position.Z)
	local dir = if flat.Magnitude > 1e-3 then flat.Unit else Movement.Brand.aim(state.character)
	local ground = LegendFx.groundY(foe)
	state.sunAt = Vector3.new(foe.X, ground + LOOK.sunRadius * 0.55, foe.Z) + dir * LOOK.sunBehind
	state.facing = -dir
	state.sun = Sunset.sun(LOOK.sunRadius)
	state.sun.place(state.sunAt, state.facing)

	local mid = (root.Position + foe) / 2
	local across = Vector3.new(-dir.Z, 0, dir.X)
	local midGround = Vector3.new(mid.X, LegendFx.groundY(mid), mid.Z)
	Sunset.tumbleweed(midGround + across * 20, midGround - across * 20, 2.2)

	if StyleKit.near(root.Position) or StyleKit.involves({ called.target }) then
		state.grade = StyleKit.grade(Sunset.GRADE)
		state.bars = StyleKit.letterbox(0.12)
		state.shapes = StyleKit.silhouettes({ state.character, called.target }, Sunset.SHADOW, Sunset.SUN)
	end
end

local function closeScreen(state: State)
	if state.closed then
		return
	end
	state.closed = true
	if state.grade then
		state.grade.stop()
	end
	if state.shapes then
		state.shapes.stop()
	end
	if state.bars then
		state.bars.close()
	end
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local root = rootOf(state.character)

	if state.called == nil then
		local p = pending[state.character]
		if p and math.abs(p.started - state.started) < 0.5 then
			state.called = p
			pending[state.character] = nil
		end
	end
	local called = state.called
	if called and not state.shown then
		show(state, called)
	end

	-- the sun sinks the whole standoff, then drops away after the shot
	local shotAt = Movement.Brand.duelShotAt(brand)
	if state.sun and state.sunAt and state.facing then
		local into = math.max(0, elapsed - brand.riseSeconds)
		local sink = into / (shotAt - brand.riseSeconds) * LOOK.sunRadius * 0.35
		if state.shot then
			sink += (elapsed - shotAt) * LOOK.sunRadius * 5
		end
		state.sun.place(state.sunAt - Vector3.new(0, sink, 0), state.facing)
	end

	-- the bells
	while state.tolled < 3 and elapsed >= Movement.Brand.duelTollAt(brand, state.tolled + 1) do
		state.tolled += 1
		local n = state.tolled
		if state.sunAt then
			LegendFx.ring(state.sunAt, LOOK.sunRadius * 2.6, LOOK.gold, false, 0.45)
		end
		if root and called then
			local mid = (root.Position + foePoint(called)) / 2 + Vector3.new(0, 6, 0)
			StyleKit.word(mid, LOOK.counts[n], 5 + n, Sunset.HALO, Sunset.SHADOW, 0.5, Enum.Font.Merriweather)
		end
	end

	-- heat shimmer along the ground between them
	if called and root and not state.shot and elapsed >= brand.riseSeconds and now >= state.shimmerAt then
		state.shimmerAt = now + LOOK.shimmerEvery
		local foe = foePoint(called)
		local u = math.random()
		local at = root.Position:Lerp(foe, u)
		local ground = LegendFx.groundY(at) + 0.6 + math.random() * 1.5
		local side = (foe - root.Position):Cross(Vector3.yAxis)
		side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
		local centre = Vector3.new(at.X, ground, at.Z) + side * (math.random() - 0.5) * 6
		LegendFx.tracer(centre - side * 2.5, centre + side * 2.5, LOOK.dust[3], 0.06, 0.08)
	end

	-- the draw
	if not state.shot and elapsed >= shotAt then
		state.shot = true
		if state.grade then
			StyleKit.flash(LOOK.white, 2)
		end
		closeScreen(state)
		local hand = handOf(state.character) or (root and root.Position) or Vector3.zero
		local foe = if called then foePoint(called) else hand + Movement.Brand.aim(state.character) * 40
		LegendFx.tracer(hand, foe, LOOK.white, 0.35, 0.12)
		LegendFx.tracer(hand, foe, LOOK.gold, 0.8, 0.07)
		LegendFx.burst(hand + Movement.Brand.aim(state.character), 3, LOOK.gold, LOOK.white, 0.3)
		LegendFx.burst(foe, 7, LOOK.gold, LOOK.white, 0.45)
		LegendFx.ring(foe, 10, LOOK.gold, false, 0.4)
		LegendFx.puff(foe - Vector3.new(0, 1.5, 0), 5, LOOK.dust, 0.6)
	end
end

local function finish(state: State)
	closeScreen(state)
	if state.sun then
		state.sun.destroy()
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

function HighNoonArt.onDuel(result: any)
	if typeof(result) ~= "table" or typeof(result.point) ~= "Vector3" then
		return
	end
	local character = characterOf(result)
	if character == nil then
		return
	end
	local target = if typeof(result.target) == "Instance" and result.target:IsA("Model") then result.target else nil
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	local called: Called = { started = started, target = target, point = result.point }
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.called = called
	else
		pending[character] = called
	end
end

function HighNoonArt.update(_dt: number, now: number, _folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "duel" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand)
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if live and state == nil then
			state = {
				started = started :: number,
				character = character,
				brand = brand,
				called = nil,
				shown = false,
				tolled = 0,
				shot = false,
				closed = false,
				shimmerAt = 0,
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

return HighNoonArt
