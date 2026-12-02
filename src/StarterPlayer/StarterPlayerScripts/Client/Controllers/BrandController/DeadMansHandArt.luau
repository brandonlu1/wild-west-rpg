--[[
	BrandController.DeadMansHandArt: what the Dead Man's Hand Legendary looks
	like (Tables.Brands DeadMansHand). The hand Wild Bill held: aces and
	eights, and a hole card. A domain move (the Genshin / Star Rail "the
	world changes round you" beat), cowboy flavoured.

	  Domain  from the draw, a ring of suit marks (VfxArt.LEGENDARY.domainRing)
	          spins on the ground round the shooter at the reach, a second one
	          turning the other way inside it, a marching dashed edge; anyone
	          on this screen standing inside sees the world cut to sepia (a
	          hard cut in, a hard cut out: light never fades)
	  Fan     the five cards fan out in the left hand while the arm draws back
	  Fling   they fly out, spinning, each to its mark: over the head of the
	          target the server picked (Results "brandMarks", nearest first),
	          or, with nobody to mark, to the spot ahead the server bursts it
	          on; there they hang, turning, gold sparks round them
	  Shots   at Movement.Brand.cardShotAt(n) a white tracer cuts from the
	          right hand to card n and it bursts: a hit burst, a shock ring,
	          the card gone; the last one bigger

	DeadMansHandArt.update(dt, now, folder, users) runs every frame;
	DeadMansHandArt.onMarks(result) takes the Results "brandMarks" message.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)
local LegendFx = require(script.Parent.LegendFx)

local DeadMansHandArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)
local ART = VfxArt.LEGENDARY

local LOOK = {
	cardSize = Vector3.new(1.7, 2.4, 0.05),
	cardBig = 1.6, -- how much bigger a card is once it hangs over its mark
	gap = 0.06, -- seconds between the cards leaving the hand
	hang = 4.6, -- studs over the target's root a card hangs
	domain = Color3.fromRGB(255, 214, 110),
	domainInner = Color3.fromRGB(255, 244, 214),
	spark = Color3.fromRGB(255, 226, 120),
	tracer = Color3.fromRGB(255, 252, 236),
	burstBody = Color3.fromRGB(255, 196, 72),
	burstCore = Color3.fromRGB(255, 255, 255),
	-- the sepia the world cuts to inside the domain
	sepia = { Saturation = -0.75, TintColor = Color3.fromRGB(255, 226, 180), Contrast = 0.18, Brightness = 0.02 },
	after = 0.25, -- seconds the domain stays after the last shot
}

type User = { character: Model, owner: Instance }
type Card = { part: BasePart, from: Vector3, mark: Model?, spot: Vector3, burst: boolean }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	right: Vector3,
	ground: number,
	reach: number,
	ring: BasePart,
	inner: BasePart,
	ringDecal: Decal,
	innerDecal: Decal,
	edge: LegendFx.DashRing,
	cards: { Card },
	marks: { Model }?,
	sparkAt: number,
}

local states: { [Model]: State } = {}
local pendingMarks: { [Model]: { started: number, targets: { Model } } } = {}
local sepia: ColorCorrectionEffect? = nil

-- Seconds into the use card n leaves the hand.
local function leaves(brand: any, n: number): number
	return (brand.drawSeconds or 0) + (brand.cardThrow or 0.15) + (n - 1) * LOOK.gap
end

-- When the whole thing is over: the last shot and a beat after it.
local function ends(brand: any): number
	return Movement.Brand.cardShotAt(brand, brand.cards or 5) + LOOK.after
end

local function flatDisc(name: string, diameter: number, texture: string, colour: Color3, parent: Instance): (BasePart, Decal)
	local p = LegendFx.part({
		Name = name,
		Size = Vector3.new(diameter, 0.05, diameter),
		Transparency = 1,
		CFrame = HIDDEN,
		Parent = parent,
	})
	local d = Instance.new("Decal")
	d.Face = Enum.NormalId.Top
	d.Texture = texture
	d.Color3 = colour
	d.Transparency = 0
	d.Parent = p
	return p, d
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local character = user.character
	local at, aim = Movement.Brand.origin(character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "DeadMansHand"
	local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
	local ground = LegendFx.groundY(at)
	local ring, ringDecal = flatDisc("Domain", reach * 2, ART.domainRing, LOOK.domain, holder)
	local inner, innerDecal = flatDisc("DomainInner", reach * 1.3, ART.domainRing, LOOK.domainInner, holder)

	local cards = {}
	for n = 1, brand.cards or 5 do
		local part = LegendFx.part({
			Name = "Card",
			Size = LOOK.cardSize,
			Transparency = 1,
			CFrame = HIDDEN,
			Parent = holder,
		})
		local face = Instance.new("Decal")
		face.Face = Enum.NormalId.Front
		face.Texture = ART.cards[((n - 1) % #ART.cards) + 1]
		face.Parent = part
		local back = Instance.new("Decal")
		back.Face = Enum.NormalId.Back
		back.Texture = ART.cardBack
		back.Parent = part
		table.insert(cards, { part = part, from = at, mark = nil, spot = at, burst = false })
	end

	holder.Parent = folder
	local state: State = {
		started = started,
		character = character,
		brand = brand,
		holder = holder,
		at = Vector3.new(at.X, ground, at.Z),
		aim = aim,
		right = Vector3.new(-aim.Z, 0, aim.X),
		ground = ground,
		reach = reach,
		ring = ring,
		inner = inner,
		ringDecal = ringDecal,
		innerDecal = innerDecal,
		edge = LegendFx.dashRing(36, LOOK.domain, 0.6),
		cards = cards,
		marks = nil,
		sparkAt = 0,
	}
	return state
end

-- Where card n hangs: over its mark's head, or (no mark) over the spot the
-- server bursts it on (BrandService.cards: ahead, fanned across the aim).
local function hangSpot(state: State, n: number): Vector3
	local mark = state.marks and state.marks[n]
	if mark and mark.Parent then
		local root = mark.PrimaryPart or mark:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			return root.Position + Vector3.new(0, LOOK.hang, 0)
		end
	end
	local point = state.at + state.aim * (12 + 3 * n) + state.right * ((n - 3) * 4)
	return point + Vector3.new(0, 3, 0)
end

local function handPos(character: Model, name: string, fallback: Vector3): Vector3
	local hand = character:FindFirstChild(name)
	return if hand and hand:IsA("BasePart") then hand.Position else fallback
end

local function tracer(from: Vector3, to: Vector3)
	local length = (to - from).Magnitude
	if length < 0.5 then
		return
	end
	local line = LegendFx.part({
		Name = "Tracer",
		Material = Enum.Material.Neon,
		Color = LOOK.tracer,
		Size = Vector3.new(0.18, 0.18, length),
		CFrame = CFrame.lookAt((from + to) / 2, to),
		Parent = Workspace:FindFirstChild("Effects") or Workspace,
	})
	Debris:AddItem(line, 0.07) -- two or three frames, then gone: a cut, not a fade
end

local function step(state: State, dt: number, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local draw = brand.drawSeconds or 0
	local character = state.character

	-- the marks, once the server has sent them for this use
	local pending = pendingMarks[character]
	if state.marks == nil and pending and math.abs(pending.started - state.started) < 0.5 then
		state.marks = pending.targets
		pendingMarks[character] = nil
	end

	-- the domain
	if elapsed >= draw then
		local spin = elapsed * 0.6
		state.ring.CFrame = CFrame.new(state.at + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, spin, 0)
		state.inner.CFrame = CFrame.new(state.at + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, -spin * 1.7, 0)
		state.edge:show(true)
		state.edge:place(state.at + Vector3.new(0, 0.2, 0), state.reach, -elapsed * 0.9)
	end

	-- the cards
	local fanAt = handPos(character, "LeftHand", state.at + Vector3.new(0, 3, 0))
	local shootFrom = handPos(character, "RightHand", state.at + Vector3.new(0, 3, 0))
	local n = #state.cards
	for i, card in state.cards do
		if card.burst then
			continue
		end
		local leave = leaves(brand, i)
		local shotAt = Movement.Brand.cardShotAt(brand, i)
		if elapsed >= shotAt then
			-- the shot: a tracer from the gun hand and the card bursts
			card.burst = true
			local spot = card.part.Position
			tracer(shootFrom, spot)
			local last = i == n
			LegendFx.burst(spot, if last then 14 else 9, LOOK.burstBody, LOOK.burstCore)
			LegendFx.ring(spot, if last then 22 else 13, LOOK.spark, false, 0.5)
			if last then
				LegendFx.ring(spot, 30, LOOK.tracer, false, 0.7)
			end
			card.part.CFrame = HIDDEN
		elseif elapsed < draw then
			card.part.CFrame = HIDDEN
		elseif elapsed < leave then
			-- fanned in the left hand, facing the shooter's front
			local look = state.aim
			local fanAngle = (i - (n + 1) / 2) * math.rad(14)
			local base = CFrame.lookAt(fanAt, fanAt + look) * CFrame.new(0, 0.9, 0)
			card.part.Size = LOOK.cardSize
			card.part.CFrame = base * CFrame.Angles(0, 0, -fanAngle) * CFrame.new(0, 0.8, -0.02 * i)
			card.from = card.part.Position
		else
			local target = hangSpot(state, i)
			local flight = brand.cardFlight or 0.45
			local u = math.clamp((elapsed - leave) / flight, 0, 1)
			local e = 1 - (1 - u) * (1 - u) * (1 - u)
			local scale = 1 + (LOOK.cardBig - 1) * e
			card.part.Size = LOOK.cardSize * Vector3.new(scale, scale, 1)
			if u < 1 then
				-- spinning out on a little arc
				local p = card.from:Lerp(target, e) + Vector3.new(0, math.sin(u * math.pi) * 3, 0)
				card.part.CFrame = CFrame.new(p) * CFrame.Angles(0, elapsed * 30 + i, math.rad(20))
			else
				-- hanging over its mark, turning slowly, bobbing
				local bob = math.sin(elapsed * 6 + i) * 0.2
				card.part.CFrame = CFrame.new(target + Vector3.new(0, bob, 0)) * CFrame.Angles(0, elapsed * 2.5 + i, 0)
				if now >= state.sparkAt then
					state.sparkAt = now + 0.12
					LegendFx.ring(card.part.Position, 4, LOOK.spark, false, 0.55)
				end
			end
		end
	end
end

local function finish(state: State)
	state.edge:destroy()
	state.holder:Destroy()
end

-- The sepia cut for whoever is on this screen: on while the local character
-- stands inside a domain under way, off (at once) the moment it isn't.
local function setSepia(on: boolean)
	if on and sepia == nil then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "DeadMansHandSepia"
		for key, value in LOOK.sepia do
			(cc :: any)[key] = value
		end
		cc.Parent = Lighting
		sepia = cc
	elseif not on and sepia then
		sepia:Destroy()
		sepia = nil
	end
end

function DeadMansHandArt.onMarks(result: any)
	if typeof(result) ~= "table" or typeof(result.targets) ~= "table" then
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
	local targets = {}
	for _, model in result.targets do
		if typeof(model) == "Instance" and model:IsA("Model") then
			table.insert(targets, model)
		else
			table.insert(targets, false :: any) -- keep the order: card n is target n
		end
	end
	-- The character's BrandStart is the clock; the server's `started` is the same one.
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	pendingMarks[character] = { started = started, targets = targets }
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.marks = targets
		pendingMarks[character] = nil
	end
end

function DeadMansHandArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	local inside = false
	local me = Players.LocalPlayer and Players.LocalPlayer.Character
	local myRoot = me and me:FindFirstChild("HumanoidRootPart")
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "cards" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < ends(brand)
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
			step(state, dt, now)
			if myRoot and myRoot:IsA("BasePart") and now - state.started >= (state.brand.drawSeconds or 0) then
				local flat = (myRoot.Position - state.at) * Vector3.new(1, 0, 1)
				if flat.Magnitude <= state.reach then
					inside = true
				end
			end
		end
	end
	for character, state in states do
		if not seen[character] then
			finish(state)
			states[character] = nil
		end
	end
	setSepia(inside)
end

return DeadMansHandArt
