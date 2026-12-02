--[[
	BrandController.CurtainCallArt: what the Curtain Call Legendary looks like
	(Tables.Brands CurtainCall, after Jhin's ult). Down on one knee with the
	long rifle, four heavy shots clear across the map, the fourth a crit.

	On the clock the server shoots with (Movement.Brand.snipeAt):
	  Kneel     Deadeye's rifle (Art.deadeye, DeadeyeArtTable) in the right
	            hand from sniperIn to sniperOut
	  Chambers  four brass rounds in a row over the head from the kneel on;
	            each blows out white as its shot goes, the fourth glows gold
	  Sight     a thin gold line from the muzzle along the aim, to the first
	            thing it meets, flickering, until the last shot
	  Shots 1-3 a white muzzle blast and ring, bigger each time, a tracer to
	            where the server says it went (Results "brandSnipe"), a burst
	            there
	  Shot 4    gold: a fat tracer, a gold ring at the muzzle and at the
	            target, a flash of light that cuts off, dust kicked up round
	            the knee, a big gold burst and shock ring where it lands

	CurtainCallArt.update(dt, now, folder, users) runs every frame;
	CurtainCallArt.onSnipe(result) takes each shot's point.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local DeadeyeArtTable = require(ReplicatedStorage.Shared.Tables.DeadeyeArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local CurtainCallArt = {}

local HIDDEN = CFrame.new(0, -10000, 0)

local LOOK = {
	rifle = {
		wood = Color3.fromRGB(104, 66, 42),
		steel = Color3.fromRGB(52, 54, 62),
		brass = Color3.fromRGB(196, 158, 82),
	},
	white = Color3.fromRGB(255, 252, 236),
	warm = Color3.fromRGB(255, 214, 140),
	gold = Color3.fromRGB(255, 196, 56),
	goldCore = Color3.fromRGB(255, 246, 196),
	loaded = Color3.fromRGB(214, 168, 80), -- a round in the chamber
	spent = Color3.fromRGB(46, 40, 36), -- an empty one
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	sight = 0.07, -- the sight line's thickness
	muzzleGuess = Vector3.new(0.42, 0.4, -4.2), -- from the root, while the rifle isn't in the hand
	flash = 0.08, -- seconds a chamber shows white as it fires
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	reach: number,
	rifle: { { part: BasePart, at: Vector3 } },
	sight: BasePart,
	board: BillboardGui,
	chambers: { Frame },
	fired: number,
	firedAt: { number },
}

local states: { [Model]: State } = {}

local function rootOf(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function chamberBoard(parent: Instance, adornee: BasePart, count: number): (BillboardGui, { Frame })
	local board = Instance.new("BillboardGui")
	board.Name = "Chambers"
	board.Size = UDim2.fromOffset(34 * count, 40)
	board.StudsOffsetWorldSpace = Vector3.new(0, 3.6, 0)
	board.AlwaysOnTop = true
	board.LightInfluence = 0
	board.Adornee = adornee
	board.Enabled = false
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row.VerticalAlignment = Enum.VerticalAlignment.Center
	row.Padding = UDim.new(0, 6)
	row.Parent = board
	local chambers = {}
	for n = 1, count do
		local round = Instance.new("Frame")
		round.Name = "Chamber" .. n
		round.BorderSizePixel = 0
		round.LayoutOrder = n
		local last = n == count
		round.Size = if last then UDim2.fromOffset(30, 30) else UDim2.fromOffset(24, 24)
		round.BackgroundColor3 = if last then LOOK.gold else LOOK.loaded
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = round
		local rim = Instance.new("UIStroke")
		rim.Thickness = if last then 3 else 2
		rim.Color = if last then LOOK.goldCore else LOOK.warm
		rim.Parent = round
		round.Parent = board
		chambers[n] = round
	end
	board.Parent = parent
	return board, chambers
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local root = rootOf(user.character)
	if root == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "CurtainCall"
	local rifle = {}
	for _, spec in DeadeyeArtTable.pieces do
		if spec.kind == "rifle" then
			local part = LegendFx.mesh("deadeye", spec.name)
			if part then
				part.Material = Enum.Material.SmoothPlastic
				part.Color = (LOOK.rifle :: any)[spec.tone] or LOOK.rifle.steel
				part.CFrame = HIDDEN
				part.Parent = holder
				table.insert(rifle, { part = part, at = spec.at })
			end
		end
	end
	local sight = LegendFx.part({
		Name = "Sight",
		Material = Enum.Material.Neon,
		Color = LOOK.gold,
		Size = Vector3.new(LOOK.sight, LOOK.sight, 1),
		CFrame = HIDDEN,
	})
	sight.Parent = holder
	local count = Movement.Brand.snipeCount(brand)
	local board, chambers = chamberBoard(holder, root, count)
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius,
		rifle = rifle,
		sight = sight,
		board = board,
		chambers = chambers,
		fired = 0,
		firedAt = {},
	}
end

-- Where the rifle's grip is this frame (nil while it isn't in the hand).
local function gripOf(state: State, elapsed: number): CFrame?
	local brand = state.brand
	if elapsed < (brand.sniperIn or 0) or elapsed >= (brand.sniperOut or 0) then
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
	if gripCF then
		return gripCF * DeadeyeArtTable.muzzle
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
	light.Brightness = 5
	light.Range = range
	light.Parent = spot
	Debris:AddItem(spot, seconds)
end

-- The shot leaving the barrel (on the clock, so it lands with the kick).
local function muzzleBlast(state: State, n: number, muzzle: Vector3)
	local count = Movement.Brand.snipeCount(state.brand)
	local last = n == count
	local grow = 1 + 0.25 * (n - 1)
	local aim = Movement.Brand.aim(state.character)
	if last then
		LegendFx.burst(muzzle + aim * 0.8, 6, LOOK.gold, LOOK.goldCore, 0.35)
		LegendFx.ring(muzzle + aim * 1.2, 9, LOOK.gold, false, 0.45)
		LegendFx.ring(muzzle + aim * 3.5, 5, LOOK.goldCore, false, 0.35)
		flashLight(muzzle, LOOK.gold, 24, 0.12)
		local root = rootOf(state.character)
		if root then
			local ground = Vector3.new(root.Position.X, LegendFx.groundY(root.Position) + 0.3, root.Position.Z)
			LegendFx.ring(ground, 12, LOOK.goldCore, true, 0.5)
			for i = 1, 6 do
				local a = i / 6 * 2 * math.pi
				LegendFx.puff(ground + Vector3.new(math.cos(a) * 2.5, 0.4, math.sin(a) * 2.5), 3.2, LOOK.dust, 0.6)
			end
		end
	else
		LegendFx.burst(muzzle + aim * 0.6, 3 * grow, LOOK.warm, LOOK.white, 0.25)
		LegendFx.ring(muzzle + aim * 1, 4.5 * grow, LOOK.white, false, 0.3)
		flashLight(muzzle, LOOK.warm, 14 * grow, 0.06)
	end
	-- the chamber blows out white, then goes dark
	local round = state.chambers[n]
	if round then
		round.BackgroundColor3 = LOOK.white
	end
	state.firedAt[n] = os.clock()
end

-- Where the shot went: a tracer from the muzzle and a burst there.
local function landed(state: State?, character: Model, n: number, point: Vector3, hit: boolean)
	local muzzle: Vector3
	local count = 4
	if state then
		muzzle = muzzleOf(state, time() - state.started)
		count = Movement.Brand.snipeCount(state.brand)
	else
		local root = rootOf(character)
		if root == nil then
			return
		end
		muzzle = root.Position + Vector3.new(0, 0.9, 0)
	end
	local last = n >= count
	local grow = 1 + 0.25 * (n - 1)
	if last then
		LegendFx.tracer(muzzle, point, LOOK.goldCore, 0.9, 0.3)
		LegendFx.tracer(muzzle, point, LOOK.gold, 1.8, 0.18)
		LegendFx.burst(point, 10, LOOK.gold, LOOK.goldCore, 0.5)
		LegendFx.ring(point, 14, LOOK.gold, false, 0.5)
		local ground = Vector3.new(point.X, LegendFx.groundY(point) + 0.3, point.Z)
		LegendFx.ring(ground, 16, LOOK.goldCore, true, 0.6)
		flashLight(point, LOOK.gold, 28, 0.12)
		if hit then
			LegendFx.puff(point, 6, LOOK.dust, 0.6)
		end
	else
		LegendFx.tracer(muzzle, point, LOOK.white, 0.35 * grow, 0.16)
		LegendFx.burst(point, (if hit then 4 else 2.5) * grow, LOOK.warm, LOOK.white, 0.3)
		if hit then
			LegendFx.ring(point, 5 * grow, LOOK.white, false, 0.3)
		end
	end
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local count = Movement.Brand.snipeCount(brand)
	local gripCF = gripOf(state, elapsed)

	-- the rifle in the hand
	local parts, cframes = {}, {}
	for _, piece in state.rifle do
		table.insert(parts, piece.part)
		table.insert(cframes, if gripCF then gripCF * CFrame.new(piece.at) else HIDDEN)
	end
	table.insert(parts, state.sight)

	-- the sight: from the kneel until the last shot, flickering
	local aiming = elapsed >= brand.riseSeconds - 0.25 and elapsed < Movement.Brand.snipeAt(brand, count)
	if aiming and gripCF then
		local muzzle = gripCF * DeadeyeArtTable.muzzle
		local aim = Movement.Brand.aim(state.character)
		local hit = Workspace:Raycast(muzzle, aim * state.reach, LegendFx.groundParams())
		local length = if hit then hit.Distance else state.reach
		local thick = LOOK.sight * (if math.random() < 0.3 then 1.8 else 1)
		state.sight.Size = Vector3.new(thick, thick, length)
		table.insert(cframes, CFrame.lookAt(muzzle, muzzle + aim) * CFrame.new(0, 0, -length / 2))
	else
		table.insert(cframes, HIDDEN)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)

	-- the chambers: up from the kneel; each white for a moment, then spent
	state.board.Enabled = elapsed >= brand.riseSeconds - 0.4 and elapsed < Brands.lasts(brand) - 0.3
	for n, round in state.chambers do
		local at = state.firedAt[n]
		if at and os.clock() - at >= LOOK.flash then
			round.BackgroundColor3 = LOOK.spent
			local rim = round:FindFirstChildOfClass("UIStroke")
			if rim then
				rim.Color = LOOK.spent
			end
		elseif at == nil and n == count then
			-- the last round pulses: full gold, then hot white, switching
			local hot = math.floor(now * 8) % 2 == 0
			round.BackgroundColor3 = if hot then LOOK.goldCore else LOOK.gold
		end
	end

	-- the shots leave the barrel on the clock
	while state.fired < count and elapsed >= Movement.Brand.snipeAt(brand, state.fired + 1) do
		state.fired += 1
		muzzleBlast(state, state.fired, muzzleOf(state, elapsed))
	end
end

local function finish(state: State)
	state.holder:Destroy()
end

function CurtainCallArt.onSnipe(result: any)
	if typeof(result) ~= "table" or typeof(result.point) ~= "Vector3" then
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
	local n = if typeof(result.shot) == "number" then result.shot else 1
	landed(states[character], character, n, result.point, result.hit == true)
end

function CurtainCallArt.update(_dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "snipe" and started ~= nil then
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

return CurtainCallArt
