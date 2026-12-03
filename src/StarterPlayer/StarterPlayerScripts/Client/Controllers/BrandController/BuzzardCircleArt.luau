--[[
	BrandController.BuzzardCircleArt: what the Buzzard Circle Legendary looks
	like (Tables.Brands BuzzardCircle). Drawn in StyleKit.Omen, the Western
	omen: flat black cut-outs and bone-white light.

	On the clock the server works with (Movement.Brand.buzzardDiveAt,
	buzzardLandAt), over the spot the shooter aimed at (Movement.Brand.target):
	  The shot    (the start of the fire phase) a bone-white tracer into the
	              sky and a burst high over the spot; a marching bone ring
	              marks the circle on the ground
	  Gathering   the buzzards sweep in from the horizon and wheel over the
	              spot, wings in the soaring V, banking; their shadows circle
	              in the dirt and spiral in. For anyone near: the colour drains
	  The dives   (Results "brandBuzzard": who each one takes) one by one a
	              bird folds its wings and drops, speed lines behind it, onto
	              its foe: three bone-white talon rakes, a black-and-bone burst,
	              black feathers see-sawing down; then it beats away
	  Gone        the last bird leaves; the ring and the colour come back

	BuzzardCircleArt.update(dt, now, folder, users) runs every frame;
	BuzzardCircleArt.onDive(result) takes which bird took whom.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local BuzzardCircleArt = {}

local Omen = StyleKit.Omen
local Manga = StyleKit.Manga

local LOOK = {
	span = 7, -- studs wingtip to wingtip
	spin = 1.4, -- radians a second round the circle
	spiral = 0.35, -- the circle starts this much wider and tightens
	bank = math.rad(24),
	from = 95, -- studs out where they come in from
	fromHeight = 45,
	leaveSeconds = 1.0,
	leaveSpeed = 48,
	lateDive = 0.6, -- seconds a bird waits for its foe before it dives at the dirt
	after = 1.1, -- seconds the art outlives the use, for the last to fly off
}

type User = { character: Model, owner: Instance }
type Dive = { started: number, n: number, target: Model?, point: Vector3 }
type Bird = {
	n: number,
	bird: any,
	shadow: any,
	from: Vector3,
	angle: number,
	radius: number,
	height: number,
	at: Vector3,
	heading: Vector3,
	dive: Dive?,
	diveStart: number?,
	diveFrom: Vector3?,
	lines: boolean,
	landed: boolean,
	leaveStart: number?,
	leaveFrom: Vector3?,
	leaveDir: Vector3?,
	gone: boolean,
}
type State = {
	started: number,
	character: Model,
	brand: any,
	centre: Vector3?,
	radius: number,
	birds: { Bird },
	dives: { [number]: Dive },
	shot: boolean,
	ring: any?,
	grade: any?,
	closed: boolean,
}

local states: { [Model]: State } = {}
local pending: { [Model]: { Dive } } = {}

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

-- Where bird `b` wheels at `elapsed` seconds into the use.
local function circling(state: State, b: Bird, elapsed: number): Vector3
	local brand = state.brand
	local into = elapsed - brand.riseSeconds
	local settle = (brand.gatherSeconds or 0.9) + (brand.circleSeconds or 0.9)
	local wide = 1 + LOOK.spiral * math.max(0, 1 - into / settle)
	local a = b.angle + LOOK.spin * into
	local centre = state.centre :: Vector3
	return centre
		+ Vector3.new(math.cos(a) * b.radius * wide, b.height + math.sin(elapsed * 1.3 + b.n) * 0.8, math.sin(a) * b.radius * wide)
end

-- Where it is before it dives: sweeping in, then wheeling.
local function flying(state: State, b: Bird, elapsed: number): Vector3
	local brand = state.brand
	local u = (elapsed - brand.riseSeconds) / (brand.gatherSeconds or 0.9)
	if u >= 1 then
		return circling(state, b, elapsed)
	end
	local k = 1 - (1 - math.max(0, u)) ^ 2
	return b.from:Lerp(circling(state, b, elapsed), k)
end

local function makeBirds(state: State)
	local brand = state.brand
	local centre = state.centre :: Vector3
	local rng = Random.new(math.floor(state.started * 1000) % 1000003)
	local count = brand.buzzards or 6
	local comeFrom = rng:NextNumber(0, 2 * math.pi)
	for n = 1, count do
		local a = comeFrom + rng:NextNumber(-0.9, 0.9)
		local b: Bird = {
			n = n,
			bird = Omen.bird(LOOK.span * rng:NextNumber(0.9, 1.15)),
			shadow = Omen.shadow(LOOK.span),
			from = centre + Vector3.new(math.cos(a) * LOOK.from, LOOK.fromHeight + rng:NextNumber(-8, 8), math.sin(a) * LOOK.from),
			angle = (n - 1) / count * 2 * math.pi + rng:NextNumber(-0.25, 0.25),
			radius = (brand.circleRadius or 9) * rng:NextNumber(0.85, 1.2),
			height = (brand.circleHeight or 26) + rng:NextNumber(-3, 3),
			at = centre,
			heading = -Vector3.zAxis,
			lines = false,
			landed = false,
			gone = false,
		}
		b.at = b.from
		table.insert(state.birds, b)
	end
end

local function divePoint(dive: Dive): Vector3
	local root = rootOf(dive.target)
	return if root then root.Position else dive.point
end

-- A bird has landed on (or beside) its foe.
local function strike(state: State, b: Bird, point: Vector3)
	local dive = b.dive
	local target = dive and dive.target
	local centre = state.centre :: Vector3
	local ground = Vector3.new(point.X, centre.Y + 0.5, point.Z)
	if target and rootOf(target) then
		Omen.talons(point, 5.5, 0.14)
		LegendFx.burst(point, 6, Omen.BLACK, Omen.BONE, 0.4)
		Omen.feathers(point, 10, 1.4)
		if b.n == #state.birds then
			LegendFx.ring(point, 12, Omen.BONE, false, 0.4)
		end
		if StyleKit.involves({ target }) then
			StyleKit.flash(Omen.BONE, 2)
		end
	else
		Omen.feathers(ground + Vector3.new(0, 1, 0), 5, 1.1)
	end
	LegendFx.puff(ground, 4, Omen.DUST, 0.6)
	LegendFx.ring(ground, 7, Omen.BONE, true, 0.35)
end

local function stepBird(state: State, b: Bird, elapsed: number)
	if b.gone then
		return
	end
	local brand = state.brand
	local centre = state.centre :: Vector3
	local diveAt = Movement.Brand.buzzardDiveAt(brand, b.n)
	local diveSeconds = brand.diveSeconds or 0.3
	if b.dive == nil then
		b.dive = state.dives[b.n]
	end
	if b.dive == nil and elapsed >= diveAt + LOOK.lateDive then
		-- no word from the server: it drops into the dirt inside the circle
		local a = b.angle + b.n
		b.dive = { started = state.started, n = b.n, target = nil, point = centre + Vector3.new(math.cos(a), 0, math.sin(a)) * state.radius * 0.5 }
	end

	local position: Vector3
	local flap, tuck = 0, 0
	if b.leaveStart then
		local t = elapsed - b.leaveStart
		if t >= LOOK.leaveSeconds then
			b.gone = true
			b.bird.destroy()
			b.shadow.destroy()
			return
		end
		position = (b.leaveFrom :: Vector3) + (b.leaveDir :: Vector3) * LOOK.leaveSpeed * t
		flap = math.sin(t * 26)
	elseif b.dive and elapsed >= diveAt then
		if b.diveStart == nil then
			b.diveStart = elapsed
			b.diveFrom = b.at
		end
		local u = math.min(1, (elapsed - (b.diveStart :: number)) / diveSeconds)
		local aim = divePoint(b.dive)
		position = (b.diveFrom :: Vector3):Lerp(aim, u * u)
		tuck = math.min(1, u * 4)
		if not b.lines then
			b.lines = true
			Manga.speedLines(b.diveFrom :: Vector3, aim, 6, 1.4, diveSeconds)
		end
		if u >= 1 and not b.landed then
			b.landed = true
			strike(state, b, aim)
			local away = Vector3.new(aim.X - centre.X, 0, aim.Z - centre.Z)
			away = if away.Magnitude > 1e-3 then away.Unit else Vector3.xAxis
			b.leaveStart = elapsed
			b.leaveFrom = aim + Vector3.new(0, 1.5, 0)
			b.leaveDir = (away + Vector3.new(0, 1.3, 0)).Unit
		end
	else
		position = flying(state, b, elapsed)
		local gathering = elapsed < brand.riseSeconds + (brand.gatherSeconds or 0.9)
		flap = if gathering then math.sin(elapsed * 14 + b.n) else 0.15 * math.sin(elapsed * 3 + b.n)
		if elapsed > diveAt - 0.25 then
			flap = math.sin(elapsed * 22) -- a hard beat, then the fold
		end
	end

	local moved = position - b.at
	if moved.Magnitude > 1e-3 then
		b.heading = moved.Unit
	end
	b.at = position
	local frame = CFrame.lookAt(position, position + b.heading)
	if tuck < 0.5 and b.leaveStart == nil then
		local toCentre = centre - position
		local bank = if frame.RightVector:Dot(toCentre) < 0 then LOOK.bank else -LOOK.bank
		frame *= CFrame.Angles(0, 0, bank)
	end
	b.bird.place(frame, flap, tuck)
	b.shadow.place(Vector3.new(position.X, centre.Y + 0.08, position.Z), math.atan2(-b.heading.X, -b.heading.Z), tuck)
end

local function closeScreen(state: State)
	if state.closed then
		return
	end
	state.closed = true
	if state.grade then
		state.grade.stop()
	end
	if state.ring then
		state.ring:destroy()
	end
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local list = pending[state.character]
	if list then
		for i = #list, 1, -1 do
			local dive = list[i]
			if math.abs(dive.started - state.started) < 0.5 then
				state.dives[dive.n] = dive
				table.remove(list, i)
			end
		end
		if #list == 0 then
			pending[state.character] = nil
		end
	end
	if state.centre == nil then
		state.centre = Movement.Brand.target(state.character)
		if state.centre == nil then
			return
		end
	end
	local centre = state.centre :: Vector3

	if not state.shot and elapsed >= brand.riseSeconds then
		state.shot = true
		local hand = handOf(state.character) or centre
		local sky = centre + Vector3.new(0, brand.circleHeight or 26, 0)
		LegendFx.tracer(hand, hand + (sky - hand).Unit * 40, Omen.BONE, 0.2, 0.08)
		LegendFx.burst(sky, 5, Omen.BLACK, Omen.BONE, 0.4)
		state.ring = LegendFx.dashRing(26, Omen.BONE, 0.35)
		state.ring:show(true)
		local root = rootOf(state.character)
		if StyleKit.near(centre, 110) or (root and StyleKit.near(root.Position)) then
			state.grade = StyleKit.grade(Omen.GRADE)
		end
		makeBirds(state)
	end
	if not state.shot then
		return
	end
	if state.ring and not state.closed then
		state.ring:place(centre + Vector3.new(0, 0.15, 0), state.radius, elapsed * 0.6)
	end
	local aloft = 0
	for _, b in state.birds do
		stepBird(state, b, elapsed)
		if not b.landed then
			aloft += 1
		end
	end
	if aloft == 0 then
		closeScreen(state)
	end
end

local function finish(state: State)
	closeScreen(state)
	for _, b in state.birds do
		if not b.gone then
			b.gone = true
			b.bird.destroy()
			b.shadow.destroy()
		end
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

function BuzzardCircleArt.onDive(result: any)
	if typeof(result) ~= "table" or typeof(result.n) ~= "number" or typeof(result.point) ~= "Vector3" then
		return
	end
	local character = characterOf(result)
	if character == nil then
		return
	end
	local target = if typeof(result.target) == "Instance" and result.target:IsA("Model") then result.target else nil
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	local dive: Dive = { started = started, n = result.n, target = target, point = result.point }
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.dives[dive.n] = dive
	else
		local list = pending[character] or {}
		table.insert(list, dive)
		pending[character] = list
	end
end

function BuzzardCircleArt.update(_dt: number, now: number, _folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "buzzards" and started ~= nil then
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
			state = {
				started = started :: number,
				character = character,
				brand = brand,
				centre = nil,
				radius = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius,
				birds = {},
				dives = {},
				shot = false,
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

return BuzzardCircleArt
