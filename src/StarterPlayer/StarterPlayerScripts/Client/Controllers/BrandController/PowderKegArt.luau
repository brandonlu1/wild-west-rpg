--[[
	BrandController.PowderKegArt: what the Powder Keg Legendary looks like
	(Tables.Brands PowderKeg). A powder barrel (Art.powderKeg,
	LegendaryArtTable) kicked down the street and shot.

	On the clock the server blasts with (Movement.Brand.kegAt, kegBlastAt):
	  Set down  it appears at the feet with a thump of dust
	  Kick      a dust ring and a puff where the foot hits it
	  Roll      it rolls along the aim, turning about its axis, hopping,
	            dust kicked up behind it; the fuse spits sparks all the way
	  Shot      a white tracer from the right hand to the keg
	  Blast     a white-hot core, an orange body, a ring of dark smoke and a
	            column of it, two shock rings flat on the ground and one
	            facing the camera, a flash of light that cuts off, and wood
	            staves flung out (they drop away)

	PowderKegArt.update(dt, now, folder, users) runs every frame.
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local LegendaryArtTable = require(ReplicatedStorage.Shared.Tables.LegendaryArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local PowderKegArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)
local ART = LegendaryArtTable.powderKeg

local LOOK = {
	wood = Color3.fromRGB(160, 100, 52),
	iron = Color3.fromRGB(60, 62, 72),
	paint = Color3.fromRGB(206, 62, 44),
	fuse = Color3.fromRGB(238, 226, 192),
	spark = Color3.fromRGB(255, 214, 90),
	sparkCore = Color3.fromRGB(255, 255, 230),
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	fire = { Color3.fromRGB(255, 150, 40), Color3.fromRGB(214, 70, 24), Color3.fromRGB(255, 226, 120) },
	smoke = { Color3.fromRGB(96, 84, 78), Color3.fromRGB(52, 44, 42), Color3.fromRGB(150, 136, 124) },
	core = Color3.fromRGB(255, 252, 226),
	body = Color3.fromRGB(255, 160, 48),
	ring = Color3.fromRGB(255, 214, 120),
	tracer = Color3.fromRGB(255, 252, 236),
	sparkEvery = 0.04,
	dustEvery = 0.06,
	staves = 12,
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	reach: number,
	pieces: { { part: BasePart, base: CFrame } },
	set: boolean,
	kicked: boolean,
	blown: boolean,
	sparkAt: number,
	dustAt: number,
	last: Vector3?,
}

local states: { [Model]: State } = {}

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local at, aim = Movement.Brand.origin(user.character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "PowderKeg"
	local pieces = {}
	for _, spec in ART.pieces do
		local part = LegendFx.mesh("powderKeg", spec.name)
		if part then
			part.Color = if spec.kind == "hoops" then LOOK.iron
				elseif spec.kind == "band" then LOOK.paint
				elseif spec.kind == "fuse" then LOOK.fuse
				else LOOK.wood
			part.CFrame = HIDDEN
			part.Parent = holder
			table.insert(pieces, { part = part, base = CFrame.new(spec.at) })
		end
	end
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		at = at,
		aim = aim,
		reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius,
		pieces = pieces,
		set = false,
		kicked = false,
		blown = false,
		sparkAt = 0,
		dustAt = 0,
		last = nil,
	}
end

-- Wood staves flung out of the blast: loose parts that fly and drop away.
local function staves(centre: Vector3, parent: Instance)
	for i = 1, LOOK.staves do
		local a = i / LOOK.staves * TAU + math.random() * 0.4
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		local stave = Instance.new("Part")
		stave.Name = "Stave"
		stave.Size = Vector3.new(0.3, 0.12, 1.6)
		stave.Color = LOOK.wood
		stave.Material = Enum.Material.SmoothPlastic
		stave.CanCollide = false
		stave.CanQuery = false
		stave.CanTouch = false
		stave.CastShadow = false
		stave.CFrame = CFrame.lookAt(centre, centre + out) * CFrame.Angles(math.random() * TAU, 0, 0)
		stave.Parent = parent
		stave.AssemblyLinearVelocity = out * (30 + math.random() * 25) + Vector3.new(0, 30 + math.random() * 25, 0)
		stave.AssemblyAngularVelocity = Vector3.new(math.random() * 20 - 10, math.random() * 20 - 10, math.random() * 20 - 10)
		Debris:AddItem(stave, 1.1)
	end
end

local function blast(state: State, centre: Vector3)
	local r = state.reach
	LegendFx.burst(centre, r * 1.3, LOOK.body, LOOK.core, 0.7)
	LegendFx.burst(centre + Vector3.new(0, 1.5, 0), r * 0.8, LOOK.core, LOOK.core, 0.55)
	LegendFx.puff(centre + Vector3.new(0, 2, 0), r * 1.1, LOOK.fire, 0.75)
	-- a ring of dark smoke round the base, a column of it going up
	for i = 1, 10 do
		local a = i / 10 * TAU
		LegendFx.puff(centre + Vector3.new(math.cos(a) * r * 0.55, 1.2, math.sin(a) * r * 0.55), r * 0.5, LOOK.smoke, 1.0)
	end
	for k = 1, 4 do
		LegendFx.puff(centre + Vector3.new(0, 3 + k * 3.2, 0), r * (0.45 + 0.1 * k), if k < 3 then LOOK.fire else LOOK.smoke, 0.9 + 0.08 * k)
	end
	local ground = Vector3.new(centre.X, LegendFx.groundY(centre) + 0.3, centre.Z)
	LegendFx.ring(ground, r * 2.2, LOOK.ring, true, 0.6)
	LegendFx.ring(ground + Vector3.new(0, 0.1, 0), r * 3, LOOK.core, true, 0.8)
	LegendFx.ring(centre + Vector3.new(0, 2, 0), r * 2, LOOK.ring, false, 0.6)
	-- a flash of light, on at full and then off
	local spot = Instance.new("Attachment")
	spot.WorldPosition = centre + Vector3.new(0, 3, 0)
	spot.Parent = Workspace.Terrain
	local light = Instance.new("PointLight")
	light.Color = LOOK.body
	light.Brightness = 6
	light.Range = r * 2
	light.Parent = spot
	Debris:AddItem(spot, 0.12)
	staves(centre, state.holder)
end

local function handPos(character: Model, fallback: Vector3): Vector3
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else fallback
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local blastAt = Movement.Brand.kegBlastAt(brand)

	if not state.blown and elapsed >= blastAt then
		state.blown = true
		local centre = state.last or Movement.Brand.kegAt(brand, blastAt - 1e-3, state.at, state.aim)
		if centre then
			LegendFx.tracer(handPos(state.character, state.at + Vector3.new(0, 3, 0)), centre, LOOK.tracer, 0.18)
			blast(state, centre)
		end
	end

	local position, rolled = Movement.Brand.kegAt(brand, elapsed, state.at, state.aim)
	if position == nil then
		for _, piece in state.pieces do
			piece.part.CFrame = HIDDEN
		end
		return
	end
	state.last = position

	if not state.set then
		state.set = true
		LegendFx.puff(position - Vector3.new(0, 0.6, 0), 4, LOOK.dust, 0.55)
	end
	if not state.kicked and elapsed >= brand.riseSeconds then
		state.kicked = true
		LegendFx.ring(position, 7, LOOK.ring, false, 0.5)
		LegendFx.puff(position - state.aim * 1.2, 5, LOOK.dust, 0.6)
	end

	-- rolling about its own X (the aim's right), toward the aim
	local turn = rolled / Movement.Brand.KEG_RADIUS
	local frame = CFrame.lookAt(position, position + state.aim) * CFrame.Angles(-turn, 0, 0)
	local parts, cframes = {}, {}
	for _, piece in state.pieces do
		table.insert(parts, piece.part)
		table.insert(cframes, frame * piece.base)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)

	-- the fuse spits sparks from the kick on; dust behind it while it rolls
	if elapsed >= brand.riseSeconds - 0.15 and now >= state.sparkAt then
		state.sparkAt = now + LOOK.sparkEvery
		LegendFx.burst(frame * ART.fuseTip, 1.4 + math.random() * 0.8, LOOK.spark, LOOK.sparkCore)
	end
	local rolling = elapsed >= brand.riseSeconds and elapsed < brand.riseSeconds + (brand.rollSeconds or 0.8)
	if rolling and now >= state.dustAt then
		state.dustAt = now + LOOK.dustEvery
		LegendFx.puff(position - state.aim * 1.4 - Vector3.new(0, 0.7, 0), 3.5, LOOK.dust, 0.55)
	end
end

local function finish(state: State)
	state.holder:Destroy()
end

function PowderKegArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "keg" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Movement.Brand.kegBlastAt(brand) + 1.2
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

return PowderKegArt
