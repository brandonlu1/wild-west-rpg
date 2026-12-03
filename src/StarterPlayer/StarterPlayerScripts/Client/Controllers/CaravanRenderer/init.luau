--[[
	CaravanRenderer (client)
	Draws the covered wagons (Server Caravans) on this device from the
	Blender pieces (tools/caravan/wagon.py, ReplicatedStorage.Art.caravan):
	the bed and bonnet on the wagon frame, the front gear (axle, tongue,
	doubletree, neck yoke) turning about the kingpin, a singletree behind
	each horse swung to its pull, four wheels rolling with the ground they
	cover, and the leather between wagon and team: each horse's two traces
	from its hames to its singletree, and four reins from the bits to the
	driver's hands. The horses themselves are HorseRenderer's, drawn here
	with the wagon. Off screen or far away a wagon and its team are drawn
	less often (RenderLod).

	The server moves the wagon by anchored CFrames, which arrive in steps;
	this eases toward them at the same rate HorseRenderer eases a hitched
	horse, so team and wagon stay together.

	Architecture: NPCs move (device side).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Caravan = require(ReplicatedStorage.Shared.Mounts.Caravan)
local CaravanMesh = require(ReplicatedStorage.Shared.Tables.CaravanMesh)
local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local CaravanRenderer = {}

CaravanRenderer.Needs = { "HorseRenderer" }

local SMOOTH = 18 -- matches HorseRenderer.Look's SMOOTH_HITCHED
local TRACE = Vector3.new(0.14, 0.06, 1)
local REIN_SAG = 0.6
local REACH = 18 -- studs a wagon and its team reach from the wagon's middle, for RenderLod

local controllers
local looks: { [Model]: any } = {}
local gates: { [Model]: RenderLod.Gate } = {} -- how often each is drawn (RenderLod)

local COLORS = {
	Bed = Color3.fromRGB(58, 92, 142),
	Rails = Color3.fromRGB(142, 102, 62),
	Bows = Color3.fromRGB(92, 64, 40),
	Canvas = Color3.fromRGB(232, 224, 204),
	Bench = Color3.fromRGB(142, 102, 62),
	BenchIrons = Color3.fromRGB(62, 60, 58),
	RearGear = Color3.fromRGB(152, 54, 38),
	BrakeShoes = Color3.fromRGB(62, 60, 58),
	Barrel = Color3.fromRGB(142, 102, 62),
	BarrelHoops = Color3.fromRGB(62, 60, 58),
	Toolbox = Color3.fromRGB(92, 64, 40),
	FrontGear = Color3.fromRGB(152, 54, 38),
	Doubletree = Color3.fromRGB(142, 102, 62),
	NeckYoke = Color3.fromRGB(142, 102, 62),
	Singletree = Color3.fromRGB(142, 102, 62),
	WheelFront = Color3.fromRGB(152, 54, 38),
	WheelRear = Color3.fromRGB(152, 54, 38),
	TireFront = Color3.fromRGB(62, 60, 58),
	TireRear = Color3.fromRGB(62, 60, 58),
}

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild("caravan")
end

local function dress(p: BasePart, color: Color3)
	p.Color = color
	p.Material = if color == COLORS.Canvas then Enum.Material.Fabric else Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Massless = true
end

local function strap(folder: Instance): BasePart
	local p = Instance.new("Part")
	p.Size = TRACE
	dress(p, Horse.LEATHER)
	p.CastShadow = false
	p.Parent = folder
	return p
end

local function build(model: Model): any
	local source = art()
	local folder = Instance.new("Model")
	folder.Name = "Look"
	local look = {
		model = model,
		folder = folder,
		meshes = source ~= nil,
		fixed = {}, -- { part, frame ("wagon" | "gear"), at }
		singletrees = {},
		wheels = {}, -- { wheel, tire, front, side }
		traces = {},
		reins = {},
		wagon = nil :: CFrame?,
		gear = nil :: CFrame?,
		rearTravel = 0,
		frontTravel = 0,
	}
	if source then
		for name, info in CaravanMesh.pieces do
			local template = source:FindFirstChild(name)
			if template == nil or not template:IsA("MeshPart") then
				continue
			end
			if info.frame == "wagon" or info.frame == "gear" then
				local p = template:Clone()
				dress(p, COLORS[name] or Color3.new(0.5, 0.5, 0.5))
				p.Parent = folder
				table.insert(look.fixed, { part = p, frame = info.frame, at = info.at })
			elseif info.frame == "singletree" then
				for _, side in { 1, -1 } do
					local p = template:Clone()
					dress(p, COLORS[name])
					p.Parent = folder
					table.insert(look.singletrees, { part = p, side = side, at = info.at })
				end
			end
		end
		for _, front in { true, false } do
			local wheel = source:FindFirstChild(if front then "WheelFront" else "WheelRear")
			local tire = source:FindFirstChild(if front then "TireFront" else "TireRear")
			if wheel and tire and wheel:IsA("MeshPart") and tire:IsA("MeshPart") then
				for _, side in { 1, -1 } do
					local w, t = wheel:Clone(), tire:Clone()
					dress(w, COLORS.WheelRear)
					dress(t, COLORS.TireRear)
					w.Parent, t.Parent = folder, folder
					table.insert(look.wheels, { wheel = w, tire = t, front = front, side = side })
				end
			end
		end
	end
	for _ = 1, 4 do
		table.insert(look.traces, strap(folder))
	end
	for _ = 1, 8 do
		table.insert(look.reins, strap(folder))
	end
	for _, p in look.reins do
		p.Size = Vector3.new(0.05, 0.05, 1)
	end
	folder.Parent = model
	return look
end

local function line(parts: { BasePart }, frames: { CFrame }, p: BasePart, from: Vector3, to: Vector3)
	local len = (to - from).Magnitude
	p.Size = Vector3.new(p.Size.X, p.Size.Y, math.max(len, 0.05))
	table.insert(parts, p)
	table.insert(frames, CFrame.lookAt((from + to) / 2, to))
end

local function update(look: any, now: number, dt: number)
	local model = look.model
	local hull = model:FindFirstChild("HumanoidRootPart")
	local gearPart = model:FindFirstChild("Gear")
	if not (hull and hull:IsA("BasePart") and gearPart and gearPart:IsA("BasePart")) then
		return
	end
	local k = 1 - math.exp(-SMOOTH * dt)
	local wagonTarget = Caravan.wagonFrame(hull.CFrame)
	local gearTarget = gearPart.CFrame
	local lastWagon, lastGear = look.wagon, look.gear
	local wagon = if lastWagon then lastWagon:Lerp(wagonTarget, k) else wagonTarget
	local gear = if lastGear then lastGear:Lerp(gearTarget, k) else gearTarget
	look.wagon, look.gear = wagon, gear
	if lastWagon then
		look.rearTravel += (wagon.Position - lastWagon.Position):Dot(wagon.LookVector)
	end
	if lastGear then
		look.frontTravel += (gear.Position - lastGear.Position):Dot(gear.LookVector)
	end

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, item in look.fixed do
		table.insert(parts, item.part)
		table.insert(frames, (if item.frame == "wagon" then wagon else gear) * CFrame.new(item.at))
	end

	-- Wheels roll with the ground they cover (rolling forward turns the top ahead).
	for _, w in look.wheels do
		local r = if w.front then CaravanMesh.frontRadius else CaravanMesh.rearRadius
		local travel = if w.front then look.frontTravel else look.rearTravel
		local spin = travel / r
		local hub = if w.front
			then gear * CFrame.new(w.side * CaravanMesh.wheelX, CaravanMesh.frontAxleY, 0)
			else wagon * CFrame.new(w.side * CaravanMesh.wheelX, CaravanMesh.rearAxle.Y, CaravanMesh.rearAxle.Z)
		local cf = if w.side > 0 then hub * CFrame.Angles(-spin, 0, 0) else hub * CFrame.Angles(0, math.pi, 0) * CFrame.Angles(spin, 0, 0)
		table.insert(parts, w.wheel)
		table.insert(frames, cf)
		table.insert(parts, w.tire)
		table.insert(frames, cf)
	end

	-- The team: draw both horses first, so their hames and bits are where they are now.
	local team = model:FindFirstChild("Team")
	local horses = {}
	if team then
		for side, name in { [1] = "Right", [-1] = "Left" } do
			local value = team:FindFirstChild(name)
			local horse = value and value:IsA("ObjectValue") and value.Value
			if horse and horse:IsA("Model") then
				controllers.HorseRenderer.update(horse, now, dt)
				horses[side] = horse
			end
		end
	end

	-- Singletrees hang from the doubletree ends, swung square to their horse's pull;
	-- each horse's traces run from its hames back to its singletree's hooks.
	for _, st in look.singletrees do
		local pivotLocal = Vector3.new(st.side * CaravanMesh.singletree.X, CaravanMesh.singletree.Y, CaravanMesh.singletree.Z)
		local pivot = gear:PointToWorldSpace(pivotLocal)
		local horse = horses[st.side]
		local hameR = horse and controllers.HorseRenderer.point(horse, "hame", 1)
		local hameL = horse and controllers.HorseRenderer.point(horse, "hame", -1)
		local pull = gear.LookVector
		if hameR and hameL then
			local mid = (hameR + hameL) / 2
			local flat = Vector3.new(mid.X - pivot.X, 0, mid.Z - pivot.Z)
			if flat.Magnitude > 0.5 then
				pull = flat.Unit
			end
		end
		local cf = CFrame.lookAt(pivot, pivot + pull)
		table.insert(parts, st.part)
		table.insert(frames, cf * CFrame.new(st.at))
		if hameR and hameL then
			local hookR = cf:PointToWorldSpace(Vector3.new(CaravanMesh.singletreeHalf + 0.1, 0, -0.18))
			local hookL = cf:PointToWorldSpace(Vector3.new(-CaravanMesh.singletreeHalf - 0.1, 0, -0.18))
			local base = if st.side > 0 then 0 else 2
			line(parts, frames, look.traces[base + 1], hameR, hookR)
			line(parts, frames, look.traces[base + 2], hameL, hookL)
		end
	end
	for i, p in look.traces do
		local shown = (if i <= 2 then horses[1] else horses[-1]) ~= nil
		local want = if shown then 0 else 1
		if p.Transparency ~= want then
			p.Transparency = want
		end
	end

	-- Reins: each horse's outside rein to the driver's hand on that side, its
	-- inside rein crossed to the other hand.
	local driverValue = model:FindFirstChild("Driver")
	local driver = driverValue and driverValue:IsA("ObjectValue") and driverValue.Value
	local handR = driver and driver:FindFirstChild("RightHand")
	local handL = driver and driver:FindFirstChild("LeftHand")
	local shownReins = 0
	if handR and handL and handR:IsA("BasePart") and handL:IsA("BasePart") then
		local i = 0
		for side, horse in horses do
			local outer = controllers.HorseRenderer.point(horse, "bit", side)
			local inner = controllers.HorseRenderer.point(horse, "bit", -side)
			if outer and inner then
				for _, pair in { { outer, if side > 0 then handR.Position else handL.Position }, { inner, if side > 0 then handL.Position else handR.Position } } do
					local a, b = pair[1], pair[2]
					local mid = (a + b) / 2 - Vector3.new(0, REIN_SAG, 0)
					line(parts, frames, look.reins[i + 1], a, mid)
					line(parts, frames, look.reins[i + 2], mid, b)
					i += 2
				end
			end
		end
		shownReins = i
	end
	for i, p in look.reins do
		local want = if i <= shownReins then 0 else 1
		if p.Transparency ~= want then
			p.Transparency = want
		end
	end

	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function untrack(model: Instance)
	local look = looks[model :: Model]
	if look then
		look.folder:Destroy()
		looks[model :: Model] = nil
	end
	gates[model :: Model] = nil
end

local function track(model: Instance)
	if model:IsA("Model") and looks[model] == nil then
		looks[model] = build(model)
	end
end

function CaravanRenderer.init(registry)
	controllers = registry
end

function CaravanRenderer.start()
	CollectionService:GetInstanceAddedSignal(Caravan.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(Caravan.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(Caravan.TAG) do
		track(model)
	end
	RunService.PreRender:Connect(function(dt)
		local now = Workspace:GetServerTimeNow()
		local view = RenderLod.view()
		for model, look in looks do
			if model.Parent == nil then
				untrack(model)
				continue
			end
			if not look.meshes and art() then
				untrack(model)
				look = build(model)
				looks[model] = look
			end
			local gate = gates[model]
			if gate == nil then
				gate = RenderLod.gate()
				gates[model] = gate
			end
			local at = if look.wagon then (look.wagon :: CFrame).Position else model:GetPivot().Position
			local step = RenderLod.step(gate, view, at, REACH, dt)
			if step == nil then
				continue
			end
			local ok, problem = pcall(update, look, now, step)
			if not ok then
				warn("[CaravanRenderer] " .. tostring(problem))
			end
		end
	end)
end

return CaravanRenderer
