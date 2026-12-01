--[[
	BrandController.HailstormArt: what the Hailstorm Brand looks like. The
	user, 2026-12-01: "like a gattling gun. so basically we would shoot the
	gattling gun in a spiral into the air, and the bullets would fall down and
	do AOE damage to everyone in a radius".

	The user's look rules: flat colours, no black outlines, no small
	particles, everything moving, light that cuts off.

	  Gatling  in the hands from the Brand's gatlingIn to gatlingOut, held at
	           the right hand's grip attachment like Deadeye's rifle. Meshes
	           from ReplicatedStorage.Art.hailstorm (ArtService), placed by
	           Shared.Tables.HailstormArtTable; plain wood, steel and brass.
	           The barrels spin up through the charge, whir through the spray
	           and wind down after.
	  Warning  a gold dashed ring on the ground at the Brand's reach round
	           where the shooter planted, from the start until the last round
	           has landed, the dashes marching round. No dark edging.
	  Spray    every round goes up as a flat streak (EffectsHud's Brand
	           tracer) out of the gatling's muzzle the way the gun pointed as
	           it fired, with the white muzzle glint; the body turns as it
	           sprays, so the streaks draw a spiral climbing round it.
	  Rain     each round comes back down as a falling streak and lands with
	           the white hit slash (EffectsHud.ShotArt.impact) where the
	           server deals its damage. When and where come from
	           Movement.Brand.rounds, the same arithmetic BrandService uses,
	           so nothing is sent.

	HailstormArt.update(dt, now, folder, users) runs every frame.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local HailstormArtTable = require(ReplicatedStorage.Shared.Tables.HailstormArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)
local ShotArt = require(script.Parent.Parent.EffectsHud.ShotArt)

local HailstormArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)

local LOOK = {
	gun = {
		wood = Color3.fromRGB(104, 66, 42),
		steel = Color3.fromRGB(58, 60, 68),
		dark = Color3.fromRGB(38, 40, 46),
		brass = Color3.fromRGB(196, 158, 82),
	},
	spin = 26, -- radians a second the barrels whir at full speed (slow enough to read on screen)
	gold = Color3.fromRGB(255, 196, 80),
	ring = {
		dashes = 24,
		fill = 0.6, -- share of each dash's slot that is drawn
		turns = 0.08, -- turns a second the dashes march round
		width = 0.45, -- studs across
		lift = 0.3, -- studs above the ground
		slots = 48, -- the ground's height is sampled at this many points round the ring
		after = 0.15, -- seconds the ring stays after the last round lands
	},
	upSpeed = 240, -- studs a second the rounds climb (drawn)
	upLife = 0.45, -- seconds a climbing streak flies before it is gone
	fallSpeed = 200, -- studs a second the rounds fall
	fallFrom = 60, -- studs above the ground a falling streak starts
	fallLean = 0.3, -- how much it leans on outward as it falls
	late = 0.15, -- a round noticed later than this (a character just streamed in) isn't drawn
}
HailstormArt.LOOK = LOOK

type User = { character: Model, owner: Instance }
type Dash = { from: Attachment, to: Attachment, line: Beam }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	gun: { { part: MeshPart, spec: any } },
	spinAngle: number,
	rounds: { any },
	up: number, -- rounds sent up so far
	down: number, -- rounds started falling so far
	landed: number, -- rounds landed so far
	centre: Vector3,
	reach: number,
	heights: { number },
	dashes: { Dash },
	lastLand: number, -- seconds into the use the last round lands
}

local states: { [Model]: State } = {}
local effects -- EffectsHud (BrandController passes it in), for the streaks and glints

function HailstormArt.setEffects(effectsHud)
	effects = effectsHud
end

local function template(name: string): MeshPart?
	local art = ReplicatedStorage:FindFirstChild("Art")
	local source = art and art:FindFirstChild("hailstorm")
	local found = source and source:FindFirstChild(name)
	return if found and found:IsA("MeshPart") then found else nil
end

local function terrainSpot(name: string): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Parent = Workspace.Terrain
	return a
end

-- Raycasts that look for the ground: past characters and every effect.
local function groundParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	for _, name in { "Effects", "FeelEffects", "Hitboxes", "PlayerHitboxes" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	return params
end

-- The ground's height at `at` (looked for from above it), or at.Y.
local function groundY(at: Vector3, params: RaycastParams): number
	local hit = Workspace:Raycast(at + Vector3.new(0, 20, 0), Vector3.new(0, -60, 0), params)
	return if hit then hit.Position.Y else at.Y
end

local function build(user: User, brand: any, started: number, folder: Instance, now: number): State?
	local character = user.character
	local at = character:GetAttribute("BrandAt")
	if typeof(at) ~= "Vector3" then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "Hailstorm"

	local gun = {}
	for _, spec in HailstormArtTable.pieces do
		local source = template(spec.name)
		if source then
			local part = source:Clone()
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Material = Enum.Material.SmoothPlastic
			part.Color = (LOOK.gun :: any)[spec.tone] or LOOK.gun.steel
			part.CFrame = HIDDEN
			part.Parent = holder
			table.insert(gun, { part = part, spec = spec })
		end
	end

	local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
	local rounds = Movement.Brand.rounds(character, reach / brand.radius)
	local params = groundParams()

	-- The warning ring: the ground's height round it, sampled once (the
	-- shooter is planted), and gold dashes between points on it.
	local r = LOOK.ring
	local heights = table.create(r.slots, at.Y)
	for i = 1, r.slots do
		local angle = (i - 1) / r.slots * TAU
		heights[i] = groundY(at + Vector3.new(-math.sin(angle) * reach, 0, -math.cos(angle) * reach), params)
	end
	local dashes = {}
	for _ = 1, r.dashes do
		local from = terrainSpot("HailstormRing")
		local to = terrainSpot("HailstormRing")
		local line = Instance.new("Beam")
		line.Attachment0 = from
		line.Attachment1 = to
		line.FaceCamera = true
		line.Segments = 1
		line.Width0 = r.width
		line.Width1 = r.width
		line.Color = ColorSequence.new(LOOK.gold)
		line.Transparency = NumberSequence.new(0)
		line.LightEmission = 0
		line.LightInfluence = 0
		line.Enabled = false
		line.Parent = from
		table.insert(dashes, { from = from, to = to, line = line })
	end

	-- Rounds already up or down when this is first seen aren't drawn.
	local elapsed = now - started
	local up, down, landed = 0, 0, 0
	local fall = LOOK.fallFrom / LOOK.fallSpeed
	for _, round in rounds do
		if elapsed - round.firedAt > LOOK.late then
			up += 1
		end
		if elapsed - (round.landsAt - fall) > LOOK.late then
			down += 1
		end
		if elapsed - round.landsAt > LOOK.late then
			landed += 1
		end
	end
	-- Each round's landing spot on the real ground.
	for _, round in rounds do
		round.ground = Vector3.new(round.ground.X, groundY(round.ground, params), round.ground.Z)
	end

	holder.Parent = folder
	return {
		started = started,
		character = character,
		brand = brand,
		holder = holder,
		gun = gun,
		spinAngle = 0,
		rounds = rounds,
		up = up,
		down = down,
		landed = landed,
		centre = at,
		reach = reach,
		heights = heights,
		dashes = dashes,
		lastLand = if #rounds > 0 then rounds[#rounds].landsAt else 0,
	}
end

-- The ground's height where the ring crosses `angle`, between the two nearest samples.
local function heightAt(state: State, angle: number): number
	local slots = LOOK.ring.slots
	local f = (angle / TAU) % 1 * slots
	local i = math.floor(f)
	local a = state.heights[i % slots + 1]
	local b = state.heights[(i + 1) % slots + 1]
	return a + (b - a) * (f - i)
end

-- How fast the barrels turn `elapsed` seconds in: up through the charge,
-- full through the spray, down through the recovery.
local function spinRate(brand: any, elapsed: number): number
	local draw = brand.drawSeconds or 0
	local charge = brand.chargeSeconds or 0
	local spray = brand.spraySeconds or 0
	local recover = brand.recoverSeconds or 0
	local share
	if elapsed < draw then
		share = 0
	elseif elapsed < draw + charge then
		share = (elapsed - draw) / charge
	elseif elapsed < draw + charge + spray then
		share = 1
	else
		share = math.max(0, 1 - (elapsed - draw - charge - spray) / math.max(recover, 0.01))
	end
	return LOOK.spin * share * share
end

local function step(state: State, dt: number, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local active = Movement.Brand.isActive(state.character, now)

	-- The gatling, in the hands while it is out; the barrels whirring.
	local hand = state.character:FindFirstChild("RightHand")
	local grip = hand and hand:FindFirstChild("RightGripAttachment")
	local out = Movement.Brand.gatlingOut(state.character, now)
	local gripCF: CFrame? = nil
	if out and hand and hand:IsA("BasePart") and grip and grip:IsA("Attachment") then
		gripCF = hand.CFrame * grip.CFrame
	end
	state.spinAngle = (state.spinAngle + spinRate(brand, elapsed) * dt) % TAU
	local parts, cframes = {}, {}
	for _, piece in state.gun do
		table.insert(parts, piece.part)
		local cf = HIDDEN
		if gripCF then
			cf = gripCF * CFrame.new(piece.spec.at)
			if piece.spec.kind == "barrels" then
				cf *= CFrame.Angles(0, 0, state.spinAngle)
			end
		end
		table.insert(cframes, cf)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	local muzzle = if gripCF then (gripCF * CFrame.new(HailstormArtTable.muzzle)).Position else nil

	-- The spray: each round up out of the muzzle, the way the gun pointed.
	local rounds = state.rounds
	while state.up < #rounds and elapsed >= rounds[state.up + 1].firedAt do
		state.up += 1
		local round = rounds[state.up]
		if muzzle and active and effects then
			effects.bullet(muzzle, round.up * LOOK.upSpeed, 0, LOOK.upLife, state.character, nil, true)
			effects.muzzleFlash(muzzle, round.up, nil, false)
		end
	end

	-- The rain: each round falls, leaning on outward, and lands with the slash.
	local fall = LOOK.fallFrom / LOOK.fallSpeed
	while state.down < #rounds and elapsed >= rounds[state.down + 1].landsAt - fall do
		state.down += 1
		local round = rounds[state.down]
		if effects then
			local outward = Vector3.new(round.up.X, 0, round.up.Z)
			local along = (Vector3.new(0, -1, 0) + outward * LOOK.fallLean).Unit
			-- Falling fallSpeed studs a second straight down (and a little
			-- outward), from fallFrom above: it lands right on time.
			local velocity = along * (LOOK.fallSpeed / -along.Y)
			local from = round.ground - velocity * fall
			effects.bullet(from, velocity, 0, fall + 0.2, nil, nil, true)
		end
	end
	while state.landed < #rounds and elapsed >= rounds[state.landed + 1].landsAt do
		state.landed += 1
		local round = rounds[state.landed]
		ShotArt.impact(round.ground + Vector3.new(0, 0.3, 0), state.landed == #rounds, Vector3.new(0, -1, 0))
	end

	-- The warning ring, until the last round is down, the dashes marching round.
	local r = LOOK.ring
	local showing = elapsed < state.lastLand + r.after
	local slot = TAU / r.dashes
	local march = TAU * r.turns * elapsed
	for index, dash in state.dashes do
		if showing then
			local a0 = march + (index - 1) * slot
			local a1 = a0 + slot * r.fill
			local c = state.centre
			dash.from.WorldPosition = Vector3.new(c.X - math.sin(a0) * state.reach, heightAt(state, a0) + r.lift, c.Z - math.cos(a0) * state.reach)
			dash.to.WorldPosition = Vector3.new(c.X - math.sin(a1) * state.reach, heightAt(state, a1) + r.lift, c.Z - math.cos(a1) * state.reach)
		end
		dash.line.Enabled = showing
	end
end

local function finish(state: State)
	for _, dash in state.dashes do
		dash.from:Destroy() -- its beam goes with it
		dash.to:Destroy()
	end
	state.holder:Destroy()
end

function HailstormArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		-- Drawn from the start until the last round has landed (the rain falls
		-- on after the shooter can move again).
		local live = false
		if brand ~= nil and brand.kind == "barrage" and started ~= nil then
			local elapsed = now - started
			local last = brand.riseSeconds + (Brands.shots(brand) - 1) * brand.shotEvery + (brand.rainDelay or 1)
			live = elapsed >= 0 and elapsed < last + LOOK.ring.after
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if live and state == nil then
			state = build(user, brand, started :: number, folder, now)
			states[character] = state
		end
		if state then
			seen[character] = true
			step(state, dt, now)
		end
	end
	-- A character that left the list (respawned, removed) ends its art.
	for character, state in states do
		if not seen[character] then
			finish(state)
			states[character] = nil
		end
	end
end

return HailstormArt
