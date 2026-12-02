--[[
	BrandController.CollateralDamageArt: what the Collateral Damage Legendary
	looks like (Tables.Brands CollateralDamage, after Graves' ult). One
	explosive shotgun slug; the kick throws the shooter back through the dirt
	(Movement.Brand.kickSpeed moves the body); the slug bursts on the first
	foe into a cone of fire and shrapnel behind them.

	  Draw      the double-barrel (Art.shotgun, LegendaryArtTable.shotgun) in
	            the hands from shotgunIn to shotgunOut; a glint as it braces
	  Shot      on the clock: a white-hot core, an orange body and a ring of
	            fire out of both barrels, a flash of light that cuts off, a
	            smoke puff
	  Skid      dust kicked up at the feet and a flat ring every few frames
	            while the kick carries the body back
	  Slug      a white-hot ball with a gold streak flying from where it was
	            fired to where the server says it bursts (Results
	            "brandSlug": from, burst, hitAt)
	  Burst     a fat burst and ring where it stops, then a fan of fire puffs,
	            bursts and white shrapnel streaks along the cone, the far ones
	            a moment later, a flat ring on the ground and a flash

	CollateralDamageArt.update(dt, now, folder, users) runs every frame;
	CollateralDamageArt.onSlug(result) takes where the slug goes.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local LegendaryArtTable = require(ReplicatedStorage.Shared.Tables.LegendaryArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local CollateralDamageArt = {}

local HIDDEN = CFrame.new(0, -10000, 0)
local ART = (LegendaryArtTable :: any).shotgun

local LOOK = {
	wood = Color3.fromRGB(122, 74, 40),
	steel = Color3.fromRGB(56, 58, 66),
	brass = Color3.fromRGB(204, 164, 84),
	core = Color3.fromRGB(255, 252, 226),
	body = Color3.fromRGB(255, 150, 40),
	gold = Color3.fromRGB(255, 200, 70),
	white = Color3.fromRGB(255, 252, 236),
	fire = { Color3.fromRGB(255, 150, 40), Color3.fromRGB(214, 70, 24), Color3.fromRGB(255, 226, 120) },
	smoke = { Color3.fromRGB(96, 84, 78), Color3.fromRGB(52, 44, 42), Color3.fromRGB(150, 136, 124) },
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	muzzleGuess = Vector3.new(0.4, 1.2, -3.2), -- from the root, while the gun isn't in the hand
	skidEvery = 0.035,
	fan = 7, -- fire lines across the cone
	shrapnel = 10,
	spread = 0.18, -- seconds the burst takes to reach the cone's far end
}

type User = { character: Model, owner: Instance }
type Slug = { from: Vector3, burst: Vector3, fireAt: number, hitAt: number }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	reach: number,
	pieces: { { part: BasePart, at: Vector3 } },
	ball: BasePart,
	braced: boolean,
	shot: boolean,
	skidAt: number,
	slug: Slug?,
	burst: boolean,
	waves: { { at: number, point: Vector3, size: number, far: boolean } },
}

local states: { [Model]: State } = {}
local pending: { [Model]: Slug } = {}

local function rootOf(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	if rootOf(user.character) == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "CollateralDamage"
	local pieces = {}
	if ART then
		for _, spec in ART.pieces do
			local part = LegendFx.mesh("shotgun", spec.name)
			if part then
				part.Material = Enum.Material.SmoothPlastic
				part.Color = if spec.kind == "wood" then LOOK.wood elseif spec.kind == "brass" then LOOK.brass else LOOK.steel
				part.CFrame = HIDDEN
				part.Parent = holder
				table.insert(pieces, { part = part, at = spec.at })
			end
		end
	end
	local ball = LegendFx.part({
		Name = "Slug",
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Color = LOOK.core,
		Size = Vector3.new(1.1, 1.1, 1.1),
		CFrame = HIDDEN,
	})
	ball.Parent = holder
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius,
		pieces = pieces,
		ball = ball,
		braced = false,
		shot = false,
		skidAt = 0,
		slug = nil,
		burst = false,
		waves = {},
	}
end

local function gripOf(state: State, elapsed: number): CFrame?
	local brand = state.brand
	if elapsed < (brand.shotgunIn or 0) or elapsed >= (brand.shotgunOut or 0) then
		return nil
	end
	local hand = state.character:FindFirstChild("RightHand")
	local grip = hand and hand:FindFirstChild("RightGripAttachment")
	if hand and hand:IsA("BasePart") and grip and grip:IsA("Attachment") then
		return hand.CFrame * grip.CFrame
	end
	return nil
end

local function muzzleOf(state: State, elapsed: number): Vector3
	local gripCF = gripOf(state, elapsed)
	if gripCF and ART then
		return gripCF * ART.muzzle
	end
	local root = rootOf(state.character)
	if root == nil then
		return Vector3.zero
	end
	local aim = Movement.Brand.aim(state.character)
	return CFrame.lookAt(root.Position, root.Position + aim) * LOOK.muzzleGuess
end

local function flashLight(at: Vector3, colour: Color3, range: number, seconds: number)
	local spot = Instance.new("Attachment")
	spot.WorldPosition = at
	spot.Parent = Workspace.Terrain
	local light = Instance.new("PointLight")
	light.Color = colour
	light.Brightness = 6
	light.Range = range
	light.Parent = spot
	Debris:AddItem(spot, seconds)
end

local function shot(state: State, muzzle: Vector3)
	local aim = Movement.Brand.aim(state.character)
	LegendFx.burst(muzzle + aim * 1, 7, LOOK.body, LOOK.core, 0.35)
	LegendFx.burst(muzzle + aim * 2.5, 4.5, LOOK.core, LOOK.core, 0.25)
	LegendFx.puff(muzzle + aim * 2, 5, LOOK.fire, 0.45)
	LegendFx.ring(muzzle + aim * 1.5, 8, LOOK.gold, false, 0.4)
	LegendFx.ring(muzzle + aim * 4, 5, LOOK.white, false, 0.3)
	LegendFx.puff(muzzle + aim * 0.5 + Vector3.new(0, 0.6, 0), 4, LOOK.smoke, 0.9)
	flashLight(muzzle, LOOK.body, 26, 0.1)
end

-- The burst where the slug stops: a big one there, then waves on along the
-- cone (queued, so the far ones come a moment later).
local function burst(state: State, point: Vector3, now: number)
	local aim = Movement.Brand.aim(state.character)
	local flat = Vector3.new(aim.X, 0, aim.Z)
	aim = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	LegendFx.burst(point, 9, LOOK.body, LOOK.core, 0.5)
	LegendFx.burst(point, 5, LOOK.core, LOOK.core, 0.3)
	LegendFx.ring(point, 11, LOOK.gold, false, 0.45)
	local ground = Vector3.new(point.X, LegendFx.groundY(point) + 0.3, point.Z)
	LegendFx.ring(ground, 10, LOOK.core, true, 0.5)
	flashLight(point, LOOK.body, state.reach * 1.5, 0.12)

	local half = math.rad((state.brand.cone or 70) / 2)
	local reach = state.reach
	for i = 0, LOOK.fan - 1 do
		local a = -half + (2 * half) * i / (LOOK.fan - 1) + (math.random() - 0.5) * 0.08
		local dir = CFrame.fromAxisAngle(Vector3.yAxis, a):VectorToWorldSpace(aim)
		for k = 1, 3 do
			local d = reach * k / 3 * (0.85 + math.random() * 0.15)
			table.insert(state.waves, {
				at = now + LOOK.spread * k / 3,
				point = point + dir * d + Vector3.new(0, 0.8 + k * 0.3, 0),
				size = 3.5 + k * 1.6,
				far = k == 3,
			})
		end
	end
	-- white-hot shrapnel streaks fanned through the cone
	for _ = 1, LOOK.shrapnel do
		local a = (math.random() * 2 - 1) * half
		local dir = CFrame.fromAxisAngle(Vector3.yAxis, a):VectorToWorldSpace(aim)
		local to = point + dir * reach * (0.8 + math.random() * 0.4) + Vector3.new(0, math.random() * 3 - 0.5, 0)
		LegendFx.tracer(point, to, LOOK.white, 0.18 + math.random() * 0.15, 0.14)
	end
	-- the ground ring at the cone's far edge
	local far = Vector3.new(point.X, ground.Y, point.Z) + aim * reach * 0.6
	LegendFx.ring(far, reach * 1.2, LOOK.gold, true, 0.55)
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local gripCF = gripOf(state, elapsed)

	if state.slug == nil then
		local p = pending[state.character]
		if p and math.abs(p.fireAt - state.started) < 0.5 then
			state.slug = { from = p.from, burst = p.burst, fireAt = state.started + brand.riseSeconds, hitAt = state.started + p.hitAt }
			pending[state.character] = nil
		end
	end

	-- the shotgun in the hands, the slug in flight
	local parts, cframes = {}, {}
	for _, piece in state.pieces do
		table.insert(parts, piece.part)
		table.insert(cframes, if gripCF then gripCF * CFrame.new(piece.at) else HIDDEN)
	end
	table.insert(parts, state.ball)
	local slug = state.slug
	if slug and not state.burst and now >= slug.fireAt then
		local span = math.max(slug.hitAt - slug.fireAt, 1e-3)
		local u = math.clamp((now - slug.fireAt) / span, 0, 1)
		local from = slug.from + Vector3.new(0, 1.2, 0)
		local at = from:Lerp(slug.burst, u)
		table.insert(cframes, CFrame.new(at))
		LegendFx.tracer(from:Lerp(slug.burst, math.max(0, u - 0.35)), at, LOOK.gold, 0.5, 0.06)
	else
		table.insert(cframes, HIDDEN)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)

	-- braced: a glint along the barrels
	if not state.braced and elapsed >= brand.riseSeconds - 0.18 then
		state.braced = true
		LegendFx.burst(muzzleOf(state, elapsed), 1.6, LOOK.gold, LOOK.white, 0.15)
	end
	-- the shot, on the clock
	if not state.shot and elapsed >= brand.riseSeconds then
		state.shot = true
		shot(state, muzzleOf(state, elapsed))
	end
	-- the skid: dust at the feet while the kick carries the body
	if Movement.Brand.kickSpeed(brand, elapsed) > 4 and now >= state.skidAt then
		state.skidAt = now + LOOK.skidEvery
		local root = rootOf(state.character)
		if root then
			local feet = Vector3.new(root.Position.X, LegendFx.groundY(root.Position) + 0.4, root.Position.Z)
			local aim = Movement.Brand.aim(state.character)
			LegendFx.puff(feet + aim * 0.8, 3 + math.random() * 1.5, LOOK.dust, 0.6)
			if math.random() < 0.35 then
				LegendFx.ring(feet, 4, LOOK.dust[3], true, 0.35)
			end
		end
	end
	-- the slug arrives
	if slug and not state.burst and now >= slug.hitAt then
		state.burst = true
		burst(state, slug.burst, now)
	end
	-- the cone's waves, as their time comes
	for i = #state.waves, 1, -1 do
		local wave = state.waves[i]
		if now >= wave.at then
			table.remove(state.waves, i)
			LegendFx.puff(wave.point, wave.size, LOOK.fire, 0.55)
			LegendFx.burst(wave.point, wave.size * 0.7, LOOK.body, LOOK.core, 0.3)
			if wave.far then
				LegendFx.puff(wave.point + Vector3.new(0, 2, 0), wave.size * 0.8, LOOK.smoke, 0.9)
			end
		end
	end
end

local function finish(state: State)
	state.holder:Destroy()
end

function CollateralDamageArt.onSlug(result: any)
	if typeof(result) ~= "table" or typeof(result.burst) ~= "Vector3" or typeof(result.from) ~= "Vector3" then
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
	local started = Movement.Brand.startedAt(character) or 0
	local hitAt = if typeof(result.hitAt) == "number" then result.hitAt else 0
	local state = states[character]
	if state and state.slug == nil then
		state.slug = {
			from = result.from,
			burst = result.burst,
			fireAt = state.started + state.brand.riseSeconds,
			hitAt = state.started + hitAt,
		}
	else
		pending[character] = { from = result.from, burst = result.burst, fireAt = started, hitAt = hitAt }
	end
end

function CollateralDamageArt.update(_dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "slug" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand) + 0.5 -- the far waves can land after the clip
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

return CollateralDamageArt
