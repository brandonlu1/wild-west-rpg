--[[
	BrandController.SilverDollarArt: what the Silver Dollar Legendary looks
	like (Tables.Brands SilverDollar). The trick-shooter's coin.

	  Flick    the coin (a thin silver disc, gold rim) leaves the left hand
	           (Movement.Brand.coinAt), flipping end over end, slowing to
	           the top of its flight, where it hangs and glints
	  Shot     a white tracer from the right hand to the coin; the coin
	           bursts in a white flash and a ring
	  Bounces  from the chain the server picked (Results "brandChain": the
	           coin, then each target's point), at Movement.Brand.ricochetAt(n)
	           a gold line cuts from one point to the next and a hit burst
	           goes off where it lands, each bounce thicker, brighter and
	           bigger than the last; the last one a big burst and two rings

	SilverDollarArt.update(dt, now, folder, users) runs every frame;
	SilverDollarArt.onChain(result) takes the Results "brandChain" message.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local SilverDollarArt = {}

local HIDDEN = CFrame.new(0, -10000, 0)

local LOOK = {
	coin = Color3.fromRGB(226, 232, 240),
	rim = Color3.fromRGB(255, 214, 92),
	coinSize = 0.9, -- across
	flips = 14, -- radians a second, end over end
	glintEvery = 0.12,
	tracer = Color3.fromRGB(255, 252, 236),
	bounceFrom = Color3.fromRGB(255, 220, 110), -- the first bounce's colour
	bounceTo = Color3.fromRGB(255, 255, 255), -- the last's
	burstBody = Color3.fromRGB(255, 196, 72),
	burstCore = Color3.fromRGB(255, 255, 255),
	lineLife = 0.14,
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	coin: BasePart,
	rim: BasePart,
	points: { Vector3 }?,
	drawn: number, -- bounces drawn so far
	shot: boolean,
	glintAt: number,
}

local states: { [Model]: State } = {}
local pending: { [Model]: { started: number, points: { Vector3 } } } = {}

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local at, aim = Movement.Brand.origin(user.character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "SilverDollar"
	local coin = LegendFx.part({
		ClassName = "Part",
		Name = "Coin",
		Shape = Enum.PartType.Cylinder,
		Color = LOOK.coin,
		Size = Vector3.new(0.1, LOOK.coinSize, LOOK.coinSize),
		CFrame = HIDDEN,
		Parent = holder,
	})
	local rim = LegendFx.part({
		ClassName = "Part",
		Name = "Rim",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Neon,
		Color = LOOK.rim,
		Size = Vector3.new(0.06, LOOK.coinSize * 1.12, LOOK.coinSize * 1.12),
		CFrame = HIDDEN,
		Parent = holder,
	})
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		at = at,
		aim = aim,
		coin = coin,
		rim = rim,
		points = nil,
		drawn = 0,
		shot = false,
		glintAt = 0,
	}
end

local function handPos(character: Model, fallback: Vector3): Vector3
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else fallback
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local character = state.character

	local p = pending[character]
	if state.points == nil and p and math.abs(p.started - state.started) < 0.5 then
		state.points = p.points
		pending[character] = nil
	end

	-- the coin
	local coinPos = Movement.Brand.coinAt(brand, elapsed, state.at, state.aim)
	if coinPos then
		local hanging = elapsed >= brand.riseSeconds - 0.08
		local spin = if hanging then elapsed * 4 else elapsed * LOOK.flips
		-- a Cylinder's axis is its X: flip it about the aim's right
		local frame = CFrame.lookAt(coinPos, coinPos + state.aim) * CFrame.Angles(spin, 0, 0) * CFrame.Angles(0, math.rad(90), 0)
		state.coin.CFrame = frame
		state.rim.CFrame = frame
		if hanging and now >= state.glintAt then
			state.glintAt = now + LOOK.glintEvery
			LegendFx.burst(coinPos, 1.8, LOOK.rim, LOOK.burstCore)
		end
	else
		state.coin.CFrame = HIDDEN
		state.rim.CFrame = HIDDEN
	end

	-- the shot at the coin
	local shotTime = brand.riseSeconds + (brand.firstShot or 0)
	if not state.shot and elapsed >= shotTime then
		state.shot = true
		local spot = Movement.Brand.coinAt(brand, shotTime, state.at, state.aim) or (state.at + Vector3.new(0, 6, 0))
		LegendFx.tracer(handPos(character, state.at + Vector3.new(0, 3, 0)), spot, LOOK.tracer, 0.16)
		LegendFx.burst(spot, 5, LOOK.coin, LOOK.burstCore)
		LegendFx.ring(spot, 9, LOOK.rim, false, 0.5)
	end

	-- the bounces
	local points = state.points
	if points then
		local total = #points - 1
		while state.drawn < total and elapsed >= Movement.Brand.ricochetAt(brand, state.drawn + 1) do
			state.drawn += 1
			local n = state.drawn
			local share = if total > 1 then (n - 1) / (total - 1) else 1
			local colour = LegendFx.lerpColor(LOOK.bounceFrom, LOOK.bounceTo, share)
			local from, to = points[n], points[n + 1]
			if from ~= to then
				LegendFx.tracer(from, to, colour, 0.16 + 0.1 * n, LOOK.lineLife)
			end
			local last = n == total
			LegendFx.burst(to, 4 + 1.4 * n, LOOK.burstBody, LOOK.burstCore)
			LegendFx.ring(to, 6 + 1.6 * n, colour, false, 0.5)
			if last then
				LegendFx.burst(to, 14, LOOK.burstCore, LOOK.burstCore, 0.6)
				LegendFx.ring(to, 24, LOOK.rim, false, 0.65)
			end
		end
	end
end

local function finish(state: State)
	state.holder:Destroy()
end

function SilverDollarArt.onChain(result: any)
	if typeof(result) ~= "table" or typeof(result.points) ~= "table" then
		return
	end
	local shooter = if typeof(result.shooter) == "number" then Players:GetPlayerByUserId(result.shooter) else nil
	local character = shooter and shooter.Character
	if character == nil and typeof(result.model) == "Instance" and result.model:IsA("Model") then
		character = result.model
	end
	if character == nil then
		return
	end
	local points = {}
	for _, point in result.points do
		if typeof(point) == "Vector3" then
			table.insert(points, point)
		end
	end
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	pending[character] = { started = started, points = points }
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.points = points
		pending[character] = nil
	end
end

function SilverDollarArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "ricochet" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Movement.Brand.ricochetAt(brand, (brand.bounces or 6) + 1) + 0.3
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if live and state == nil then
			state = build(user, brand, started :: number, folder)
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
end

return SilverDollarArt
