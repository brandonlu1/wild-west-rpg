--[[
	BrandController.InkBrandArt: what the Ink Brand Legendary looks like
	(Tables.Brands InkBrand). Drawn in StyleKit.Ink, the sumi-e look (Okami,
	Samurai Champloo): a brush circle (ensō) painted into the dirt.

	On the clock the server works with (Movement.Brand.inkStrokeAt,
	inkSealAt, inkEruptAt, inkCentre):
	  Strokes  the ensō on the ground (VfxArt.INK.enso, one cell further per
	           shot), a brush flick from the gun to where the brush is and an
	           ink splat there
	  Seal     the circle closed; for anyone near the world goes sumi-e grey
	           (a one-frame paper flash first); a red hanko stamp with 烙
	           ("brand") slams down by the flick; ink blades hold the feet of
	           whoever it caught (Results "brandInk")
	  Erupt    ink blades all over the circle, ink clouds, strokes flicked up
	           out of the ground, the colour snaps back; the circle breaks
	           apart and is gone

	InkBrandArt.update(dt, now, folder, users) runs every frame;
	InkBrandArt.onInk(result) takes who the circle holds.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local InkBrandArt = {}

local Ink = StyleKit.Ink
local INK = VfxArt.INK

local LOOK = {
	-- the brush in the ensō sheet (tools/vfx/draw_ink_textures.py START and
	-- SWEEP): where it goes down and how far round it goes, image angles
	-- (0 = right, counter-clockwise, y up)
	start = math.rad(200),
	sweep = math.rad(338),
	stampSize = 4.2,
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	centre: Vector3,
	frame: CFrame,
	reach: number,
	panel: BasePart,
	image: Texture,
	strokes: number,
	sealed: boolean,
	erupted: boolean,
	broken: boolean,
	held: { Model }?,
	gripped: boolean,
	grade: any?,
	stamp: BasePart?,
	stampAt: number,
}

local states: { [Model]: State } = {}
local pending: { [Model]: { started: number, held: { Model } } } = {}

local function rootOf(model: Model?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Show one cell of the 3 x 3 ensō sheet: the Texture tiles the whole sheet
-- over three panel widths and the offsets pick the cell (checked in Studio
-- 2026-12-02: offsets (1, 2) panel widths show cell 7).
local function setCell(state: State, index: number)
	local width = state.panel.Size.X
	state.image.OffsetStudsU = (index % 3) * width
	state.image.OffsetStudsV = math.floor(index / 3) * width
	state.image.Transparency = 0
end

-- Where the brush tip is, `t` of the way round (0..1), on the ground.
local function tipAt(state: State, t: number): Vector3
	local a = LOOK.start - LOOK.sweep * t
	local r = state.reach
	-- On a Top face the picture's top points along the part's +Z and its
	-- right along -X (a Decal and a Texture, checked in Studio 2026-12-02).
	-- The panel looks back at the shooter, so its +Z runs along the aim and
	-- the painting reads upright from behind the gun.
	local offset = Vector3.new(-math.cos(a) * r, 0, math.sin(a) * r)
	return state.frame:PointToWorldSpace(offset)
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local at, aim = Movement.Brand.origin(user.character)
	if at == nil then
		return nil
	end
	local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
	local centre = Movement.Brand.inkCentre(brand, at, aim)
	local ground = LegendFx.groundY(centre)
	local flat = Vector3.new(aim.X, 0, aim.Z)
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	local floor = Vector3.new(centre.X, ground + 0.08, centre.Z)
	local frame = CFrame.lookAt(floor, floor - flat)

	local holder = Instance.new("Folder")
	holder.Name = "InkBrand"
	local width = reach * INK.ensoCell / INK.ensoRadius
	local panel = LegendFx.part({ Name = "Enso", Transparency = 1, Size = Vector3.new(width, 0.05, width), CFrame = frame })
	panel.Parent = holder
	local image = Instance.new("Texture")
	image.Face = Enum.NormalId.Top
	image.Texture = INK.enso
	image.StudsPerTileU = width * 3
	image.StudsPerTileV = width * 3
	image.Color3 = Ink.INK
	image.Transparency = 1
	image.Parent = panel
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		centre = floor,
		frame = frame,
		reach = reach,
		panel = panel,
		image = image,
		strokes = 0,
		sealed = false,
		erupted = false,
		broken = false,
		held = nil,
		gripped = false,
		stampAt = 0,
	}
end

local function stamp(state: State)
	-- by the end of the flick, just outside the circle
	local at = tipAt(state, 1.02)
	local out = (at - state.centre)
	out = Vector3.new(out.X, 0, out.Z)
	out = if out.Magnitude > 1e-3 then out.Unit else Vector3.xAxis
	local spot = at + out * 3.5
	local size = LOOK.stampSize
	local seal = LegendFx.part({
		Name = "Hanko",
		Color = Ink.SEAL,
		Size = Vector3.new(size, 0.12, size),
		CFrame = CFrame.new(spot.X, LegendFx.groundY(spot) + 0.1, spot.Z) * state.frame.Rotation * CFrame.Angles(0, math.rad(8), 0),
	})
	seal.Parent = state.holder
	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Top
	surface.LightInfluence = 0
	surface.Parent = seal
	local glyph = Instance.new("TextLabel")
	glyph.BackgroundTransparency = 1
	glyph.Size = UDim2.fromScale(0.8, 0.8)
	glyph.Position = UDim2.fromScale(0.1, 0.1)
	glyph.Text = "烙"
	glyph.TextScaled = true
	glyph.TextColor3 = Ink.PAPER
	glyph.Font = Enum.Font.GothamBlack
	glyph.Parent = surface
	state.stamp = seal
	state.stampAt = os.clock()
end

local function grip(state: State, life: number)
	state.gripped = true
	for _, model in state.held or {} do
		local root = rootOf(model)
		if root then
			Ink.spikes(root.Position - Vector3.new(0, 2.5, 0), 6, 1.6, 3.2, life)
			Ink.cloud(root.Position - Vector3.new(0, 2, 0), 3, 0.6)
		end
	end
end

local function erupt(state: State)
	local r = state.reach
	Ink.spikes(state.centre, 24, r * 0.95, 7, 0.75)
	for i = 1, 7 do
		local a = i / 7 * 2 * math.pi
		local at = state.centre + Vector3.new(math.cos(a), 0, math.sin(a)) * r * 0.55 + Vector3.new(0, 1.5, 0)
		Ink.cloud(at, r * 0.45, 0.8)
	end
	Ink.cloud(state.centre + Vector3.new(0, 2, 0), r * 0.7, 0.9)
	for _ = 1, 6 do
		local a = math.random() * 2 * math.pi
		local base = state.centre + Vector3.new(math.cos(a), 0, math.sin(a)) * r * math.random()
		Ink.flick(base, base + Vector3.new((math.random() - 0.5) * 3, 9 + math.random() * 5, (math.random() - 0.5) * 3), 1.4, 0.3)
	end
	for _, model in state.held or {} do
		local root = rootOf(model)
		if root then
			Ink.cloud(root.Position, 5, 0.7)
		end
	end
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local total = brand.strokes or 6

	if state.held == nil then
		local p = pending[state.character]
		if p and math.abs(p.started - state.started) < 0.5 then
			state.held = p.held
			pending[state.character] = nil
		end
	end

	-- the strokes
	while state.strokes < total and elapsed >= Movement.Brand.inkStrokeAt(brand, state.strokes + 1) do
		state.strokes += 1
		local n = state.strokes
		setCell(state, n - 1)
		local tip = tipAt(state, n / total)
		local hand = state.character:FindFirstChild("RightHand")
		local from = if hand and hand:IsA("BasePart") then hand.Position else state.centre + Vector3.new(0, 3, 0)
		Ink.flick(from, tip, 0.9, 0.22)
		Ink.splat(tip, 4.5, Movement.Brand.inkEruptAt(brand) - elapsed + 0.4)
		Ink.cloud(tip + Vector3.new(0, 0.8, 0), 2.6, 0.55)
	end

	-- the seal
	if not state.sealed and elapsed >= Movement.Brand.inkSealAt(brand) then
		state.sealed = true
		setCell(state, 6)
		stamp(state)
		if StyleKit.near(state.centre) then
			StyleKit.flash(Ink.PAPER, 1)
			state.grade = StyleKit.grade(Ink.GRADE)
		end
	end
	if state.sealed and not state.gripped and state.held then
		grip(state, math.max(0.2, Movement.Brand.inkEruptAt(brand) - elapsed + 0.05))
	end
	-- the stamp slams down: big for three frames, then its size
	if state.stamp then
		local k = if os.clock() - state.stampAt < 0.05 then 1.6 else 1
		state.stamp.Size = Vector3.new(LOOK.stampSize * k, 0.12, LOOK.stampSize * k)
	end

	-- the eruption
	local eruptAt = Movement.Brand.inkEruptAt(brand)
	if not state.erupted and elapsed >= eruptAt then
		state.erupted = true
		setCell(state, 7)
		erupt(state)
		if state.grade then
			StyleKit.flash(Ink.INK, 1)
			state.grade.stop()
			state.grade = nil
		end
	end
	if state.erupted and not state.broken and elapsed >= eruptAt + 0.3 then
		state.broken = true
		setCell(state, 8)
		if state.stamp then
			state.stamp:Destroy()
			state.stamp = nil
		end
	end
	if state.broken and elapsed >= eruptAt + 0.7 then
		state.image.Transparency = 1
	end
end

local function finish(state: State)
	if state.grade then
		state.grade.stop()
	end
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

function InkBrandArt.onInk(result: any)
	if typeof(result) ~= "table" then
		return
	end
	local character = characterOf(result)
	if character == nil then
		return
	end
	local held: { Model } = {}
	if typeof(result.held) == "table" then
		for _, model in result.held do
			if typeof(model) == "Instance" and model:IsA("Model") then
				table.insert(held, model)
			end
		end
	end
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.held = held
	else
		pending[character] = { started = started, held = held }
	end
end

function InkBrandArt.update(_dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "ink" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < math.max(Brands.lasts(brand), Movement.Brand.inkEruptAt(brand) + 0.9)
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

return InkBrandArt
