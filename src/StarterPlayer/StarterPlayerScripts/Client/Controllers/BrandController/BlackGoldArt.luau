--[[
	BrandController.BlackGoldArt: what the Black Gold Legendary looks like
	(Tables.Brands BlackGold). Drawn in StyleKit.Boomtown: an oil strike,
	glossy black crude with a rainbow sheen, then flat anime fire.

	On the clock the server works with (Movement.Brand.gushAt, igniteAt,
	gushBurnAt), on the spot the shooter aimed at (Movement.Brand.target):
	  The strike  (the start of the fire phase) a tracer into the dirt and
	              black spurts where it hit; then (gushAt) a gusher bursts
	              thirty studs up, its crown boiling, raining glossy gobs over
	              everyone in reach; a slick spreads under it with rainbow
	              sheen drifting on it, splats where the gobs land. For anyone
	              near: the colour goes cold and heavy
	  The light   (igniteAt) the second shot: a tracer, one white frame, the
	              gusher turns into a column of flat anime fire that drops and
	              spreads over the whole slick, "BOOM", fireballs thrown out of
	              it fall burning; the colour swings hot
	  Burning     the flames re-cut every other frame; each burn a ring of
	              fire and black smoke climbing; then the fire cuts out and the
	              slick lies scorched

	BlackGoldArt.update(dt, now, folder, users) runs every frame.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local BlackGoldArt = {}

local Boomtown = StyleKit.Boomtown

local LOOK = {
	column = 30, -- studs the gusher stands
	width = 2.6,
	shoot = 0.12, -- seconds it takes to reach its height
	gobEvery = 0.045,
	splats = 26, -- at most, per use
	spurts = 4,
	fireTongues = 16,
	pillar = 0.3, -- seconds the fire stands as a column before it spreads
	spread = 0.25,
	flameHeight = 8,
	smokeEvery = 0.12,
	fireballs = 12,
	after = 0.5,
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	target: Vector3?,
	radius: number,
	shot: boolean,
	gushed: boolean,
	lit: boolean,
	burned: number,
	out: boolean,
	gobAt: number,
	smokeAt: number,
	splats: number,
	column: BasePart?,
	crown: { BasePart },
	pool: any?,
	fire: any?,
	grade: any?,
}

local states: { [Model]: State } = {}

local function alive(model: Model): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return humanoid == nil or humanoid.Health > 0
end

local function handOf(character: Model): Vector3?
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else nil
end

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function holder(): Instance
	return workspace:FindFirstChild("Effects") or workspace
end

local function removeGusher(state: State)
	if state.column then
		state.column:Destroy()
		state.column = nil
	end
	for _, ball in state.crown do
		ball:Destroy()
	end
	table.clear(state.crown)
end

-- A gob thrown out of the crown to land somewhere inside the reach; a splat
-- where it lands.
local function throwGob(state: State, now: number, lit: boolean)
	local target = state.target :: Vector3
	local top = target + Vector3.new(0, LOOK.column, 0)
	local a = math.random() * 2 * math.pi
	local reach = state.radius * math.sqrt(math.random()) * 0.95
	local up = 6 + math.random() * 14
	local gravity = 70
	local flight = (up + math.sqrt(up * up + 2 * gravity * LOOK.column)) / gravity
	local velocity = Vector3.new(math.cos(a) * reach / flight, up, math.sin(a) * reach / flight)
	local remaining = state.started + Brands.lasts(state.brand) + LOOK.after - now
	Boomtown.gob(top, velocity, 0.9 + math.random() * 0.8, target.Y + 0.3, lit, function(where: Vector3)
		if lit then
			LegendFx.burst(where + Vector3.new(0, 1, 0), 3, Boomtown.FIRE[3], Boomtown.FIRE[1], 0.3)
		elseif state.splats < LOOK.splats and remaining > 0.6 then
			state.splats += 1
			Boomtown.splat(where, 2.2 + math.random() * 1.6, math.max(0.6, remaining - flight))
		end
	end)
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	if state.target == nil then
		state.target = Movement.Brand.target(state.character)
		if state.target == nil then
			return
		end
	end
	local target = state.target :: Vector3
	local up = Vector3.yAxis
	local gushAt = Movement.Brand.gushAt(brand)
	local igniteAt = Movement.Brand.igniteAt(brand)
	local ticks = brand.burnTicks or 2
	local fireEnd = Movement.Brand.gushBurnAt(brand, ticks) + 0.2

	-- the first shot: into the dirt, the ground spits black
	if not state.shot and elapsed >= brand.riseSeconds then
		state.shot = true
		local hand = handOf(state.character) or target
		LegendFx.tracer(hand, target + up * 0.3, Boomtown.GLOSS, 0.18, 0.07)
		LegendFx.burst(target + up * 0.6, 3, Boomtown.OIL, Boomtown.GLOSS, 0.3)
		for _ = 1, LOOK.spurts do
			local a = math.random() * 2 * math.pi
			Boomtown.gob(target + up * 0.4, Vector3.new(math.cos(a) * 3, 14 + math.random() * 8, math.sin(a) * 3), 0.6, target.Y + 0.3, false, nil)
		end
	end

	-- the gusher
	if not state.gushed and elapsed >= gushAt then
		state.gushed = true
		state.column = LegendFx.part({
			Name = "Gusher",
			Shape = Enum.PartType.Cylinder,
			Color = Boomtown.OIL,
			Reflectance = 0.3,
			Size = Vector3.new(1, LOOK.width, LOOK.width),
			Parent = holder(),
		})
		for _ = 1, 5 do
			table.insert(state.crown, LegendFx.part({ Name = "Gusher", Shape = Enum.PartType.Ball, Color = Boomtown.OIL, Reflectance = 0.3, Size = Vector3.one * 2.6, Parent = holder() }))
		end
		state.pool = Boomtown.pool(target)
		LegendFx.ring(target + up * 0.3, state.radius * 1.6, Boomtown.OIL, true, 0.4)
		LegendFx.burst(target + up * 2, 6, Boomtown.OIL, Boomtown.GLOSS, 0.35)
		local root = rootOf(state.character)
		if StyleKit.near(target, 110) or (root and StyleKit.near(root.Position)) then
			state.grade = StyleKit.grade(Boomtown.GRADE)
		end
	end
	if state.column and not state.lit then
		local u = math.min(1, (elapsed - gushAt) / LOOK.shoot)
		local h = math.max(1, LOOK.column * u)
		local wobble = math.sin(elapsed * 30) * 0.15
		state.column.Size = Vector3.new(h, LOOK.width + wobble, LOOK.width + wobble)
		local parts, cframes = { state.column }, { CFrame.new(target + up * (h / 2)) * CFrame.Angles(0, 0, math.pi / 2) }
		for i, ball in state.crown do
			local a = i / #state.crown * 2 * math.pi + elapsed * 9
			local boil = 1.1 + math.random() * 0.9
			ball.Size = Vector3.one * (1.8 + math.random() * 1.6)
			table.insert(parts, ball)
			table.insert(cframes, CFrame.new(target + up * h + Vector3.new(math.cos(a) * boil, math.random() * 1.2, math.sin(a) * boil)))
		end
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		if state.pool then
			state.pool.grow(state.radius * math.min(1, (elapsed - gushAt) / 0.8))
		end
		if u >= 1 and now >= state.gobAt then
			state.gobAt = now + LOOK.gobEvery
			throwGob(state, now, false)
		end
	end

	-- the light
	if not state.lit and elapsed >= igniteAt then
		state.lit = true
		removeGusher(state)
		local hand = handOf(state.character) or target
		LegendFx.tracer(hand, target + up * 4, Boomtown.FIRE[1], 0.22, 0.08)
		if state.grade then
			StyleKit.flash(Boomtown.FIRE[1], 2)
			state.grade.set(Boomtown.BLAZE)
		end
		if state.pool then
			state.pool.grow(state.radius)
		end
		state.fire = Boomtown.fire(LOOK.fireTongues)
		state.fire.set(target, 3.5, LOOK.column)
		LegendFx.burst(target + up * 6, 14, Boomtown.FIRE[3], Boomtown.FIRE[1], 0.5)
		LegendFx.ring(target + up * 0.4, state.radius * 2.6, Boomtown.FIRE[2], true, 0.5)
		StyleKit.word(target + up * 16, "BOOM", 8, Boomtown.FIRE[2], Boomtown.OIL, 0.6)
		for _ = 1, LOOK.fireballs do
			throwGob(state, now, true)
		end
	end
	if not state.lit then
		return
	end

	-- burning
	if state.fire and not state.out then
		local into = elapsed - igniteAt
		if into < LOOK.pillar then
			state.fire.set(target, 3.5, LOOK.column * (1 - 0.15 * into / LOOK.pillar))
		else
			local u = math.min(1, (into - LOOK.pillar) / LOOK.spread)
			local radius = 3.5 + (state.radius - 3.5) * u
			local height = LOOK.column * 0.85 + (LOOK.flameHeight - LOOK.column * 0.85) * u
			state.fire.set(target, radius, height)
		end
		if now >= state.smokeAt then
			state.smokeAt = now + LOOK.smokeEvery
			local drift = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * state.radius
			LegendFx.puff(target + drift * 0.6 + up * (LOOK.flameHeight + 4 + math.random() * 10), 7 + math.random() * 4, Boomtown.SMOKE, 1.0)
		end
	end
	while state.burned < ticks and elapsed >= Movement.Brand.gushBurnAt(brand, state.burned + 1) do
		state.burned += 1
		LegendFx.ring(target + up * 0.3, state.radius * 2.2, Boomtown.FIRE[3], true, 0.4)
		LegendFx.puff(target + up * (LOOK.flameHeight + 8), 12, Boomtown.SMOKE, 1.1)
	end
	if not state.out and elapsed >= fireEnd then
		state.out = true
		if state.fire then
			state.fire.stop()
			state.fire = nil
		end
		if state.pool then
			state.pool.scorch()
		end
		if state.grade then
			state.grade.stop()
			state.grade = nil
		end
		LegendFx.puff(target + up * 3, 10, Boomtown.SMOKE, 0.9)
	end
end

local function finish(state: State)
	removeGusher(state)
	if state.fire then
		state.fire.stop()
	end
	if state.pool then
		state.pool.destroy()
	end
	if state.grade then
		state.grade.stop()
	end
end

function BlackGoldArt.update(_dt: number, now: number, _folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "gusher" and started ~= nil then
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
				target = nil,
				radius = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius,
				shot = false,
				gushed = false,
				lit = false,
				burned = 0,
				out = false,
				gobAt = 0,
				smokeAt = 0,
				splats = 0,
				crown = {},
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
end

return BlackGoldArt
