--[[
	BrandController.PointBlankArt: what the Point Blank Legendary looks like
	(Tables.Brands PointBlank). Drawn in StyleKit.Manga, the impact-frame look
	(Jujutsu Kaisen's Black Flash, One Punch Man): black lightning, red
	sparks, speed lines, slammed-in sound words.

	On the clock the server works with (Movement.Brand.dashSpeed, blastAt):
	  Coil     black lightning crackling round the gun hand, red sparks
	  Dash     black and white speed lines streaking past the body
	  Shot     for the shooter and the foe, Feel's stark black-and-white
	           impact frame; for everyone, black and red lightning from the
	           gun into the foe, a white shock ring, black and red sparks
	           and a slammed-in "ドンッ!!"
	  Launch   (Results "brandPointBlank": who, from where to where, how long)
	           speed lines along the flight, a white streak behind the body,
	           and where it stops a dust crash and "ドゴォ"

	PointBlankArt.update(dt, now, folder, users) runs every frame;
	PointBlankArt.onBlast(result) takes the launch.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local PointBlankArt = {}

local Manga = StyleKit.Manga

local LOOK = {
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	crackleEvery = 0.05,
	-- how long the shot may wait for the server's result (who was hit) before
	-- it is drawn without it
	resultWait = 0.12,
}

type User = { character: Model, owner: Instance }
type Launch = { started: number, target: Model?, point: Vector3, finish: Vector3, flight: number, at: number }
type State = {
	started: number,
	character: Model,
	brand: any,
	launch: Launch?,
	launched: boolean,
	crashed: boolean,
	dashed: boolean,
	shot: boolean,
	crackleAt: number,
	trailFrom: Vector3?,
}

local states: { [Model]: State } = {}
local pending: { [Model]: Launch } = {}

local function rootOf(model: Model?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function handOf(character: Model): Vector3?
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else nil
end

local function randomUnit(): Vector3
	local v = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5)
	return if v.Magnitude > 1e-3 then v.Unit else Vector3.yAxis
end

local function shot(state: State, target: Model?)
	local aim = Movement.Brand.aim(state.character)
	local root = rootOf(state.character)
	local hand = handOf(state.character) or (if root then root.Position else Vector3.zero)
	local foe = rootOf(target)
	local point = if foe then foe.Position else hand + aim * 2.5
	Manga.impact({ state.character, target })
	for _ = 1, 3 do
		Manga.bolt(hand, point + randomUnit() * 1.2, Manga.BLACK, 0.26, 0.22)
	end
	for _ = 1, 2 do
		Manga.bolt(hand, point + randomUnit() * 1.6, Manga.RED, 0.1, 0.18)
	end
	Manga.sparks(point, 14, Manga.RED, 0.3)
	Manga.sparks(point, 10, Manga.BLACK, 0.3)
	LegendFx.ring(point, 9, Manga.WHITE, false, 0.3)
	LegendFx.burst(point, 5, Manga.WHITE, Manga.WHITE, 0.25)
	StyleKit.word(point + Vector3.new(0, 3.5, 0), "ドンッ!!", 4.5, Manga.WHITE, Manga.BLACK, 0.6)
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local blastAt = Movement.Brand.blastAt(brand)
	local root = rootOf(state.character)
	local aim = Movement.Brand.aim(state.character)

	if state.launch == nil then
		local p = pending[state.character]
		if p and math.abs(p.started - state.started) < 0.5 then
			state.launch = p
			pending[state.character] = nil
		end
	end

	-- the coil: black lightning round the gun hand
	if elapsed >= brand.riseSeconds - 0.2 and elapsed < blastAt and now >= state.crackleAt then
		state.crackleAt = now + LOOK.crackleEvery
		local hand = handOf(state.character)
		if hand then
			Manga.bolt(hand, hand + randomUnit() * 2.2, Manga.BLACK, 0.12, 0.1)
			if math.random() < 0.5 then
				Manga.sparks(hand, 3, Manga.RED, 0.15)
			end
		end
	end
	-- the dash
	if not state.dashed and elapsed >= brand.riseSeconds and root then
		state.dashed = true
		local distance = brand.dashDistance or 14
		Manga.speedLines(root.Position - aim * 6, root.Position + aim * distance, 16, 2.6, (brand.actSeconds or 0.2) + 0.1)
	end
	-- the shot, on the clock, once the result says who was hit (or a moment late)
	if not state.shot and elapsed >= blastAt and (state.launch ~= nil or elapsed >= blastAt + LOOK.resultWait) then
		state.shot = true
		shot(state, state.launch and state.launch.target)
	end

	-- the launch
	local launch = state.launch
	if launch and not state.launched then
		state.launched = true
		launch.at = now
		if launch.target then
			Manga.speedLines(launch.point, launch.finish, 22, 2.4, launch.flight + 0.25)
		end
	end
	if launch and state.launched and not state.crashed then
		local foe = rootOf(launch.target)
		if foe and now - launch.at < launch.flight + 0.1 then
			local from = state.trailFrom or launch.point
			LegendFx.tracer(from, foe.Position, Manga.WHITE, 0.9, 0.1)
			state.trailFrom = foe.Position
		end
		if launch.target and now - launch.at >= launch.flight then
			state.crashed = true
			local at = if foe and (foe.Position - launch.finish).Magnitude < 12 then foe.Position else launch.finish
			local ground = Vector3.new(at.X, LegendFx.groundY(at) + 0.3, at.Z)
			LegendFx.puff(ground + Vector3.new(0, 1, 0), 7, LOOK.dust, 0.7)
			LegendFx.ring(ground, 12, Manga.WHITE, true, 0.45)
			Manga.sparks(at, 10, Manga.BLACK, 0.3)
			StyleKit.word(at + Vector3.new(0, 4, 0), "ドゴォ", 4, Manga.BLACK, Manga.WHITE, 0.55)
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

function PointBlankArt.onBlast(result: any)
	if typeof(result) ~= "table" or typeof(result.point) ~= "Vector3" or typeof(result.finish) ~= "Vector3" then
		return
	end
	local character = characterOf(result)
	if character == nil then
		return
	end
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	local launch: Launch = {
		started = started,
		target = if typeof(result.target) == "Instance" and result.target:IsA("Model") then result.target else nil,
		point = result.point,
		finish = result.finish,
		flight = if typeof(result.flight) == "number" then math.clamp(result.flight, 0.05, 1) else 0.25,
		at = 0,
	}
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.launch = launch
	else
		pending[character] = launch
	end
end

function PointBlankArt.update(_dt: number, now: number, _folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "pointblank" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand) + 0.5
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			states[character] = nil
			state = nil
		end
		if live and state == nil then
			state = {
				started = started :: number,
				character = character,
				brand = brand,
				launch = nil,
				launched = false,
				crashed = false,
				dashed = false,
				shot = false,
				crackleAt = 0,
				trailFrom = nil,
			}
			states[character] = state
		end
		if state then
			seen[character] = true
			step(state, now)
		end
	end
	for character in states do
		if not seen[character] then
			states[character] = nil
		end
	end
	for character in pending do
		if character.Parent == nil then
			pending[character] = nil
		end
	end
end

return PointBlankArt
