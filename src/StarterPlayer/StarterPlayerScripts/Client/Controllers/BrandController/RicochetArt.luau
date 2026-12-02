--[[
	BrandController.RicochetArt: what the Ricochet Legendary looks like
	(Tables.Brands Ricochet). Drawn in StyleKit.Neon, the Trigger polygon
	look (Promare, Edgerunners): flat neon pinks, cyans and limes, everything
	made of triangles and hexagons.

	  Flip      as the gun flips up by the face, a cyan hexagon off the hand
	  Shot      on the clock: a pink hexagon and a starburst of long
	            triangles at the muzzle
	  Bolt      a neon diamond flying the run the server worked out (Results
	            "brandRicochet": each foe, where, when), shedding a flat
	            triangle every frame
	  Bounce    at each foe: a widening hexagon in the next palette colour
	            and flat triangle shards flung out, more each bounce
	  Last      a big starburst, a double hexagon, a burst of shards and,
	            for anyone near, a two-frame pink flash
	  No foe    the bolt runs to the first wall (`miss`) and shatters there

	RicochetArt.update(dt, now, folder, users) runs every frame;
	RicochetArt.onRun(result) takes the run.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local RicochetArt = {}

local Neon = StyleKit.Neon
local HIDDEN = CFrame.new(0, -10000, 0)

local LOOK = {
	missSpeed = 140,
}

type User = { character: Model, owner: Instance }
type Run = { started: number, from: Vector3, points: { Vector3 }, times: { number }, miss: Vector3? }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	bolt: BasePart,
	run: Run?,
	flipped: boolean,
	shot: boolean,
	reached: number,
	done: boolean,
	last: Vector3?,
	tick: number,
}

local states: { [Model]: State } = {}
local pending: { [Model]: Run } = {}

local function handOf(character: Model): Vector3?
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else nil
end

local function build(user: User, brand: any, started: number, folder: Instance): State
	local holder = Instance.new("Folder")
	holder.Name = "Ricochet"
	local bolt = LegendFx.part({ Name = "Bolt", Material = Enum.Material.Neon, Color = Neon.PALETTE[2], Size = Vector3.new(0.55, 0.55, 1.8), CFrame = HIDDEN })
	bolt.Parent = holder
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		bolt = bolt,
		run = nil,
		flipped = false,
		shot = false,
		reached = 0,
		done = false,
		last = nil,
		tick = 0,
	}
end

-- Where the bolt is `elapsed` seconds into the use (nil: not flying), and
-- which leg it is on.
local function boltAt(state: State, elapsed: number): (Vector3?, number)
	local run = state.run
	if run == nil then
		return nil, 0
	end
	local rise = state.brand.riseSeconds
	if elapsed < rise then
		return nil, 0
	end
	local from, t0 = run.from, rise
	if #run.points == 0 then
		if run.miss == nil then
			return nil, 0
		end
		local span = math.max(0.05, (run.miss - from).Magnitude / LOOK.missSpeed)
		if elapsed >= rise + span then
			return nil, 1
		end
		return from:Lerp(run.miss, (elapsed - rise) / span), 1
	end
	for k, point in run.points do
		local t1 = run.times[k] or t0
		if elapsed < t1 then
			return from:Lerp(point, math.clamp((elapsed - t0) / math.max(t1 - t0, 1e-3), 0, 1)), k
		end
		from, t0 = point, t1
	end
	return nil, #run.points + 1
end

local function bounce(k: number, total: number, point: Vector3, along: Vector3)
	local colour = Neon.PALETTE[(k % #Neon.PALETTE) + 1]
	Neon.hex(point, 2.6 + k * 0.35, colour, along, 0.35)
	Neon.shards(point, 6 + k, 0.9, 26 + k * 3, 0.45)
	if k == total then
		Neon.star(point, 14, 9, 0.5)
		Neon.hex(point, 6, Neon.PALETTE[1], along, 0.45)
		Neon.hex(point, 4, Neon.PALETTE[2], Vector3.yAxis, 0.4)
		Neon.shards(point, 18, 1.2, 40, 0.55)
		if StyleKit.near(point, 60) then
			StyleKit.flash(Neon.PALETTE[1], 2)
		end
	end
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local aim = Movement.Brand.aim(state.character)

	if state.run == nil then
		local p = pending[state.character]
		if p and math.abs(p.started - state.started) < 0.5 then
			state.run = p
			pending[state.character] = nil
		end
	end

	-- the flip, the shot
	if not state.flipped and elapsed >= (brand.pistolIn or 0.12) then
		state.flipped = true
		local hand = handOf(state.character)
		if hand then
			Neon.hex(hand, 1.4, Neon.PALETTE[2], aim, 0.25)
		end
	end
	if not state.shot and elapsed >= brand.riseSeconds then
		state.shot = true
		local hand = handOf(state.character)
		if hand then
			local muzzle = hand + aim * 0.9
			Neon.hex(muzzle, 2, Neon.PALETTE[1], aim, 0.3)
			Neon.star(muzzle, 8, 3, 0.25)
		end
	end

	-- the bolt
	local at, leg = boltAt(state, elapsed)
	if at then
		local from = state.last or at - aim
		local dir = at - from
		local look = if dir.Magnitude > 1e-3 then CFrame.lookAt(at, at + dir) else CFrame.new(at)
		state.bolt.CFrame = look * CFrame.Angles(0, 0, math.rad(45 + elapsed * 900))
		state.bolt.Color = Neon.PALETTE[((leg - 1) % #Neon.PALETTE) + 1]
		state.tick += 1
		if state.tick % 2 == 0 then
			Neon.shards(at, 1, 0.7, 3, 0.18)
		end
		state.last = at
	else
		state.bolt.CFrame = HIDDEN
	end

	-- the bounces, each as the bolt gets there
	local run = state.run
	if run then
		local total = #run.points
		while state.reached < total and elapsed >= (run.times[state.reached + 1] or math.huge) do
			state.reached += 1
			local k = state.reached
			local point = run.points[k]
			local before = if k > 1 then run.points[k - 1] else run.from
			local along = point - before
			bounce(k, total, point, if along.Magnitude > 1e-3 then along.Unit else aim)
		end
		if total == 0 and run.miss and not state.done and leg >= 1 and at == nil then
			state.done = true
			Neon.shards(run.miss, 10, 0.9, 20, 0.4)
			Neon.hex(run.miss, 2.5, Neon.PALETTE[3], aim, 0.3)
		end
	end
end

local function finish(state: State)
	state.holder:Destroy()
end

local function characterOf(result: any): Model?
	local shooter = if typeof(result.shooter) == "number" then Players:GetPlayerByUserId(result.shooter) else nil
	local character = shooter and shooter.Character
	if character == nil and typeof(result.model) == "Instance" and result.model:IsA("Model") then
		character = result.model
	end
	return character
end

function RicochetArt.onRun(result: any)
	if typeof(result) ~= "table" or typeof(result.from) ~= "Vector3" then
		return
	end
	local character = characterOf(result)
	if character == nil then
		return
	end
	local points: { Vector3 } = {}
	local times: { number } = {}
	if typeof(result.points) == "table" and typeof(result.times) == "table" then
		for k, point in result.points do
			local t = result.times[k]
			if typeof(point) == "Vector3" and typeof(t) == "number" then
				table.insert(points, point)
				table.insert(times, t)
			end
		end
	end
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	local run: Run = {
		started = started,
		from = result.from,
		points = points,
		times = times,
		miss = if typeof(result.miss) == "Vector3" then result.miss else nil,
	}
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.run = run
	else
		pending[character] = run
	end
end

function RicochetArt.update(_dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "ricochet" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand) + 0.6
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
	for character in pending do
		if character.Parent == nil then
			pending[character] = nil
		end
	end
end

return RicochetArt
