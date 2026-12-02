--[[
	BrandController.GunKataArt: what the Gun Kata Legendary looks like
	(Tables.Brands GunKata). Omnislash with two revolvers.

	The body never moves: it vanishes where it stands, and a double of it
	(a copy of the character, guns and all, playing the same clip in step)
	flickers from target to target on the clock the server hits with
	(Movement.Brand.kataJump, kataShotAt). The targets are the server's
	(Results "brandKata"); with nobody in reach the double shoots the air in
	a ring round the spot.

	  Draw      both hands to the holsters, a gold glint on each
	  Charge    coiled, a gold ring tightening on the ground
	  Vanish    a white burst, a ring and a puff of dust; the body is gone
	  Jumps     at each jump the double is at its target from a new side,
	            in that jump's pose (STYLES, the order of the clip's poses):
	            a gold streak from where it was, a gold afterimage left
	            there, a white flicker where it lands; at the shot a flash
	            from both barrels, two white tracers, a gold hit burst
	  Back      a last streak home and the body is there again in a burst
	  Twirl     both guns spun round the fingers, glinting
	  Click     the guns home: every target bursts at once, a ring stands
	            up round each, and a gold ring runs out over the ground

	GunKataArt.update(dt, now, folder, users) runs every frame;
	GunKataArt.onKata(result) takes the Results "brandKata" message.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local GunKataArt = {}

local TAU = 2 * math.pi
local UP = Vector3.new(0, 1, 0)
local HIDDEN = CFrame.new(0, -10000, 0)
local BARREL_TIP = CFrame.new(0, 0.33, -1.3) -- a pistol's barrel tip in grip space (GunProp.build)

-- The clip's six jump poses, in order (tools/animations/make_clips.py
-- gun_kata): how the double's root sits round its target. `side` is the
-- turn (degrees) from the line back toward the user, so each jump comes in
-- from somewhere new; `out` how far from the target, `up` how high.
local STYLES = {
	{ name = "lunge", side = 0, out = 3.2, up = 0 },
	{ name = "inverted", side = 100, out = 2.0, up = 6.5 }, -- upside down above them
	{ name = "slide", side = 210, out = 3.6, up = -1.6 }, -- low, leaned back
	{ name = "crossed", side = -70, out = 3.0, up = 0 },
	{ name = "roll", side = 150, out = 3.6, up = 2.6 }, -- rolled on its side in the air
	{ name = "back", side = 35, out = 1.9, up = 0 }, -- its back to them, firing behind
}

local LOOK = {
	gold = Color3.fromRGB(255, 206, 72),
	goldCore = Color3.fromRGB(255, 246, 200),
	white = Color3.fromRGB(255, 255, 255),
	streak = Color3.fromRGB(255, 222, 120),
	tracer = Color3.fromRGB(255, 252, 236),
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	ghostLife = 0.22, -- seconds an afterimage stays (then cut)
	streakWidth = 0.35,
	glintEvery = 0.07,
	emptyReach = 9, -- with nobody in reach: the ring of air shots round the spot
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	targets: { Model? }?,
	points: { Vector3 }?,
	double: Model?,
	track: AnimationTrack?,
	tried: boolean, -- the double was attempted
	hidden: boolean, -- the real body is hidden
	jump: number, -- the jump the double is at (0: none yet)
	shot: number, -- shots drawn
	spot: Vector3?, -- where the double's root is
	aimed: { Vector3 }, -- each jump's target point, for the click
	glinted: boolean,
	coiled: boolean,
	vanished: boolean,
	back: boolean,
	clicked: boolean,
	glintAt: number,
}

local states: { [Model]: State } = {}
local pending: { [Model]: { started: number, targets: { Model? }, points: { Vector3 } } } = {}

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function clipId(): number?
	local entry = Movement.Config.Library.gunKata
	return entry and entry.id
end

-- The real body seen (false: hidden, guns and all). Local only.
local function showBody(character: Model, visible: boolean)
	local value = if visible then 0 else 1
	for _, item in character:GetDescendants() do
		if item:IsA("BasePart") or item:IsA("Decal") then
			item.LocalTransparencyModifier = value
		end
	end
end

-- A copy of the character to pose at each target: no scripts, no tags or
-- attributes (so nothing takes it for a Brand user), nothing it can touch,
-- its root anchored, playing the Gun Kata clip held at a time we set.
local function makeDouble(character: Model, parent: Instance): (Model?, AnimationTrack?)
	local was = character.Archivable
	character.Archivable = true
	local ok, copy = pcall(function()
		return character:Clone()
	end)
	character.Archivable = was
	if not ok or copy == nil then
		return nil, nil
	end
	for _, tag in copy:GetTags() do
		copy:RemoveTag(tag)
	end
	for name in copy:GetAttributes() do
		copy:SetAttribute(name, nil)
	end
	for _, item in copy:GetDescendants() do
		if item:IsA("LuaSourceContainer") or item:IsA("Sound") or item:IsA("BillboardGui") or item:IsA("ProximityPrompt") or item:IsA("ForceField") then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
			item.CastShadow = false
			item.Anchored = false
			item.LocalTransparencyModifier = 0
		elseif item:IsA("Decal") then
			item.LocalTransparencyModifier = 0
		end
	end
	local root = rootOf(copy)
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	local id = clipId()
	if root == nil or humanoid == nil or id == nil then
		copy:Destroy()
		return nil, nil
	end
	root.Anchored = true
	root.CFrame = HIDDEN
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	copy.Name = "KataDouble"
	copy.Parent = parent
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local animation = Instance.new("Animation")
	animation.AnimationId = "rbxassetid://" .. id
	local track = animator:LoadAnimation(animation)
	track.Priority = Enum.AnimationPriority.Action4
	track:Play(0, 1, 0)
	return copy, track
end

-- A gold, see-through copy of the double where it is now, cut after a blink.
local function afterimage(double: Model, parent: Instance)
	local model = Instance.new("Model")
	model.Name = "KataGhost"
	for _, part in double:GetDescendants() do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Name ~= "Handle" and part.Transparency < 1 then
			LegendFx.part({
				Name = part.Name,
				Material = Enum.Material.Neon,
				Color = LOOK.gold,
				Transparency = 0.35,
				Size = part.Size * 0.97,
				CFrame = part.CFrame,
				Parent = model,
			})
		end
	end
	model.Parent = parent
	Debris:AddItem(model, LOOK.ghostLife)
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local at, aim = Movement.Brand.origin(user.character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "GunKata"
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		at = at,
		aim = aim,
		targets = nil,
		points = nil,
		double = nil,
		track = nil,
		tried = false,
		hidden = false,
		jump = 0,
		shot = 0,
		spot = nil,
		aimed = {},
		glinted = false,
		coiled = false,
		vanished = false,
		back = false,
		clicked = false,
		glintAt = 0,
	}
end

-- Jump n's target point: the target's body now, else where the server saw
-- it, else (nobody in reach) a spot in the air round the start.
local function targetPoint(state: State, n: number): Vector3
	local targets, points = state.targets, state.points
	local model = targets and targets[n]
	if model and model.Parent then
		local root = rootOf(model)
		if root then
			return root.Position
		end
	end
	if points and points[n] then
		return points[n]
	end
	local a = (n - 1) / 6 * TAU
	local turn = CFrame.fromAxisAngle(UP, a)
	return state.at + Vector3.new(0, 3, 0) + turn:VectorToWorldSpace(state.aim) * LOOK.emptyReach
end

-- Where the double's root goes for jump n, at `point`.
local function placeFor(state: State, n: number, point: Vector3): CFrame
	local style = STYLES[((n - 1) % #STYLES) + 1]
	local home = state.at - point
	local flat = Vector3.new(home.X, 0, home.Z)
	local toward = if flat.Magnitude > 0.5 then flat.Unit else -state.aim
	local side = CFrame.fromAxisAngle(UP, math.rad(style.side)):VectorToWorldSpace(toward)
	local position = point + side * style.out + UP * style.up
	local level = Vector3.new(point.X, position.Y, point.Z)
	if style.name == "inverted" then
		return CFrame.lookAt(position, point, -UP)
	elseif style.name == "roll" then
		return CFrame.lookAt(position, point) * CFrame.Angles(0, 0, math.rad(90))
	elseif style.name == "back" then
		return CFrame.lookAt(position, position + side)
	end
	return CFrame.lookAt(position, level)
end

local function muzzles(double: Model): { Vector3 }
	local out = {}
	for _, name in { "GunProp", "GunPropLeft" } do
		local prop = double:FindFirstChild(name)
		local handle = prop and prop:IsA("Model") and prop.PrimaryPart
		if handle then
			table.insert(out, (handle.CFrame * BARREL_TIP).Position)
		end
	end
	return out
end

local function hands(model: Model): { Vector3 }
	local out = {}
	for _, name in { "RightHand", "LeftHand" } do
		local hand = model:FindFirstChild(name)
		if hand and hand:IsA("BasePart") then
			table.insert(out, hand.Position)
		end
	end
	return out
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local character = state.character
	local root = rootOf(character)
	local draw = brand.drawSeconds or 0.3
	local backAt = Movement.Brand.kataBackAt(brand)
	local clickAt = Movement.Brand.kataClickAt(brand)

	local p = pending[character]
	if state.targets == nil and p and math.abs(p.started - state.started) < 0.5 then
		state.targets, state.points = p.targets, p.points
		pending[character] = nil
	end

	-- draw: a glint at each holster; charge: a ring tightening
	if not state.glinted and elapsed >= (brand.pistolIn or 0.15) then
		state.glinted = true
		for _, spot in hands(character) do
			LegendFx.burst(spot, 2.2, LOOK.gold, LOOK.white)
		end
	end
	if not state.coiled and elapsed >= draw then
		state.coiled = true
		LegendFx.ring(state.at + Vector3.new(0, 0.3, 0), 12, LOOK.gold, true, 0.35)
	end
	-- the double, made once the guns are in the hands
	if not state.tried and elapsed >= draw - 0.05 then
		state.tried = true
		state.double, state.track = makeDouble(character, state.holder)
	end

	-- vanish
	if not state.vanished and elapsed >= brand.riseSeconds then
		state.vanished = true
		local spot = if root then root.Position else state.at + Vector3.new(0, 3, 0)
		LegendFx.burst(spot, 7, LOOK.gold, LOOK.white, 0.5)
		LegendFx.ring(spot, 12, LOOK.white, false, 0.45)
		LegendFx.puff(state.at + Vector3.new(0, 0.8, 0), 6, LOOK.dust, 0.6)
		state.spot = spot
	end
	local away = elapsed >= brand.riseSeconds and elapsed < backAt
	if away ~= state.hidden then
		state.hidden = away
		showBody(character, not away)
	elseif away then
		showBody(character, false) -- keep it hidden (a respawned limb, the camera)
	end

	-- the jumps
	local double, track = state.double, state.track
	if track then
		track.TimePosition = math.clamp(elapsed, 0, track.Length > 0 and track.Length - 1e-3 or elapsed)
	end
	local n = Movement.Brand.kataJump(brand, elapsed)
	if n and n ~= state.jump then
		state.jump = n
		local point = targetPoint(state, n)
		state.aimed[n] = point
		local frame = placeFor(state, n, point)
		if double and state.spot and n > 1 then
			afterimage(double, state.holder)
		end
		if state.spot then
			LegendFx.tracer(state.spot, frame.Position, LOOK.streak, LOOK.streakWidth, 0.1)
		end
		local droot = double and rootOf(double)
		if droot then
			droot.CFrame = frame
		end
		state.spot = frame.Position
		LegendFx.burst(frame.Position, 3.5, LOOK.white, LOOK.goldCore, 0.3)
	end
	while state.shot < state.jump and elapsed >= Movement.Brand.kataShotAt(brand, state.shot + 1) do
		state.shot += 1
		local point = state.aimed[state.shot] or targetPoint(state, state.shot)
		local from = if double then muzzles(double) else {}
		if #from == 0 and state.spot then
			from = { state.spot }
		end
		for _, muzzle in from do
			LegendFx.burst(muzzle, 2.4, LOOK.gold, LOOK.white, 0.25)
			LegendFx.tracer(muzzle, point, LOOK.tracer, 0.14, 0.06)
		end
		LegendFx.burst(point, 6, LOOK.gold, LOOK.white, 0.45)
		LegendFx.ring(point, 7, LOOK.goldCore, false, 0.35)
	end

	-- back
	if not state.back and elapsed >= backAt then
		state.back = true
		if double then
			afterimage(double, state.holder)
			local droot = rootOf(double)
			if droot then
				droot.CFrame = HIDDEN
			end
		end
		local home = if root then root.Position else state.at + Vector3.new(0, 3, 0)
		if state.spot then
			LegendFx.tracer(state.spot, home, LOOK.streak, LOOK.streakWidth, 0.1)
		end
		LegendFx.burst(home, 7, LOOK.white, LOOK.goldCore, 0.45)
		LegendFx.ring(state.at + Vector3.new(0, 0.3, 0), 14, LOOK.gold, true, 0.45)
	end

	-- the twirl: glints at the spinning guns
	if state.back and not state.clicked and now >= state.glintAt then
		state.glintAt = now + LOOK.glintEvery
		for _, spot in hands(character) do
			LegendFx.burst(spot + Vector3.new(0, 0.2, 0), 1.6 + math.random() * 0.8, LOOK.gold, LOOK.white, 0.2)
		end
	end

	-- the click: everyone drops
	if not state.clicked and elapsed >= clickAt then
		state.clicked = true
		local done: { [any]: boolean } = {}
		local any = false
		local real = state.points ~= nil and #state.points > 0 -- nobody in reach: nothing to drop
		for j = 1, if real then state.jump else 0 do
			local model = state.targets and state.targets[j]
			local key = model or j
			if done[key] then
				continue
			end
			done[key] = true
			any = true
			local point = targetPoint(state, j)
			LegendFx.burst(point, 12, LOOK.gold, LOOK.white, 0.6)
			LegendFx.ring(point, 14, LOOK.white, false, 0.5)
			LegendFx.puff(point + Vector3.new(0, 1, 0), 6, LOOK.dust, 0.6)
		end
		for _, spot in hands(character) do
			LegendFx.burst(spot, 3, LOOK.white, LOOK.goldCore, 0.25)
		end
		LegendFx.ring(state.at + Vector3.new(0, 0.3, 0), if any then 60 else 24, LOOK.gold, true, 0.6)
	end
end

local function finish(state: State)
	if state.hidden then
		state.hidden = false
		showBody(state.character, true)
	end
	if state.track then
		state.track:Stop(0)
	end
	state.holder:Destroy()
end

function GunKataArt.onKata(result: any)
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
	local targets: { Model? } = {}
	local points: { Vector3 } = {}
	-- a target model this client hasn't streamed in arrives as nil: its point stands in
	local count = math.max(#result.targets, if typeof(result.points) == "table" then #result.points else 0)
	for n = 1, count do
		local model = result.targets[n]
		targets[n] = if typeof(model) == "Instance" and model:IsA("Model") then model else nil
		local point = typeof(result.points) == "table" and result.points[n]
		if typeof(point) == "Vector3" then
			points[n] = point
		end
	end
	local started = Movement.Brand.startedAt(character) or (if typeof(result.started) == "number" then result.started else 0)
	local state = states[character]
	if state and math.abs(state.started - started) < 0.5 then
		state.targets, state.points = targets, points
	else
		pending[character] = { started = started, targets = targets, points = points }
	end
end

function GunKataArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "kata" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Movement.Brand.kataClickAt(brand) + 0.6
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

return GunKataArt
