--[[
	TestRack (server)
	Three racks beside the WeaponStand holding every weapon and tool that has
	clips, so each can be taken and its animations tried one at a time (user,
	2026-12-02: "put the tools and weapons and stuff in the weapons stand in
	our test world so i can test them individually").

	  Weapons  rifle, shotgun, knife, fists, dynamite, throwing knife
	  Tools    lasso, pickaxe, gold pan, shovel, lantern
	  Gear     spyglass, lockpicks, bear trap, tonic, camp kit

	What each rack holds comes from Tables.TestKit (generated from the review
	reel: tools/animations/weapons/export_testkit.py); each item hangs on its
	slot as the same box prop the reel shows (Util.BoxProp). Every slot has a
	Take prompt (G, like the WeaponStand) carrying the item's id in its
	TestItem attribute. Taking, holding and playing happen on the taker's
	client (TestKitController): no remotes, nothing saved, nothing given.

	Except the rifle and the shotgun (2026-12-02): they are real long guns
	now (key 2, Shared.Movement.LongGun). Their prompt reads "Carry": it
	sets the taker's Player attribute "RackLongGun" to the gun's key in
	Tables.Guns (LONG_GUNS below), which outlives a respawn; the same prompt
	again clears it. WeaponService puts it on the character as the carried
	long gun, over the worn one. TestKitController leaves those two prompts
	alone.

	They are loaners, not owned: WeaponService marks them LongLoaner, and
	the rack lends them only to testers (in Studio, or the game's owner), so
	nobody else fires a gun they don't own. TestKitController hides their
	prompts from everyone else.

	The racks stand on an arc around the spawn, the WeaponStand in the middle.
	To take them out: set ENABLED to false.
]]

local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BoxProp = require(ReplicatedStorage.Shared.Util.BoxProp)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)

local TestRack = {}

local ENABLED = true

-- Rack items that are real long guns: the rack id -> its key in Tables.Guns.
-- (TestKitController keeps the same small map.)
local LONG_GUNS = { rifle = "TrailbossRepeater", shotgun = "MessengerGun" }
TestRack.LONG_GUNS = LONG_GUNS

local LOOK = {
	-- The arc: centred here, the WeaponStand (0, 0, -16) at its far point.
	centre = Vector3.new(0, 0, 20),
	radius = 36,
	-- Degrees round the arc for each rack's middle (0 = the WeaponStand), by name.
	angle = { Weapons = -36, Tools = 36, Gear = 67 },
	slot = 3.6, -- studs between slots
	fit = 3.0, -- the longest side a prop may show at on its slot
	wood = Color3.fromRGB(122, 82, 50),
	darkWood = Color3.fromRGB(86, 56, 34),
	cream = Color3.fromRGB(250, 238, 214),
	gold = Color3.fromRGB(255, 196, 80),
}

local function block(name: string, size: Vector3, cframe: CFrame, colour: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = colour
	part.Material = Enum.Material.Wood
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Two lines of text on the +Z face of a part (toward the spawn).
local function sign(part: BasePart, top: string, bottom: string, topColour: Color3)
	part.CanCollide = false
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back -- +Z
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0
	gui.Parent = part
	local function line(text: string, y: number, height: number, colour: Color3)
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, height)
		label.Position = UDim2.fromScale(0, y)
		label.Font = Enum.Font.GothamBlack
		label.TextScaled = true
		label.TextColor3 = colour
		label.Text = text
		label.Parent = gui
	end
	line(top, 0.06, 0.52, topColour)
	line(bottom, 0.6, 0.34, LOOK.gold)
end

-- The item's prop hanging on its slot, tip to the right, fitted to the slot.
local function display(item, slot: CFrame, parent: Instance)
	local shape = item.show and TestKit.props[item.show]
	if shape == nil then
		return
	end
	local probe = BoxProp.build(item.show, shape)
	local _, extents = probe:GetBoundingBox()
	probe:Destroy()
	local longest = math.max(extents.X, extents.Y, extents.Z)
	local scale = math.clamp(LOOK.fit / math.max(longest, 0.1), 0.5, 1.6)
	local model = BoxProp.build(item.show, shape, scale)
	model.Name = item.id
	-- Grip space -Z (the tip) along the rack's +X.
	model:PivotTo(slot * CFrame.Angles(0, -math.pi / 2, 0))
	local centre = model:GetBoundingBox().Position
	model:PivotTo(CFrame.new(slot.Position - centre) * model:GetPivot())
	model.Parent = parent
end

local function prompt(item, at: CFrame, parent: Instance)
	local spot = Instance.new("Part")
	spot.Name = "Take" .. item.id
	spot.Size = Vector3.new(1, 1, 1)
	spot.CFrame = at
	spot.Transparency = 1
	spot.Anchored = true
	spot.CanCollide = false
	spot.CanQuery = false
	spot.CanTouch = false
	spot.Parent = parent
	local p = Instance.new("ProximityPrompt")
	p.ActionText = if LONG_GUNS[item.id] then "Carry" else "Take"
	p.ObjectText = item.name
	p.KeyboardKeyCode = Enum.KeyCode.G -- E is the roll
	p.GamepadKeyCode = Enum.KeyCode.DPadRight
	p.HoldDuration = 0
	p.MaxActivationDistance = 7
	p.RequiresLineOfSight = false
	p:SetAttribute("TestItem", item.id)
	p.Parent = spot
end

local function rack(info, parent: Instance)
	local degrees = LOOK.angle[info.name] or 0
	local a = math.rad(degrees)
	local spot = LOOK.centre + Vector3.new(math.sin(a), 0, -math.cos(a)) * LOOK.radius
	local ground = Workspace:Raycast(spot + Vector3.new(0, 50, 0), Vector3.new(0, -100, 0))
	local y = if ground then ground.Position.Y else spot.Y
	-- +Z faces the arc's centre (the spawn side), like the WeaponStand.
	local base = CFrame.new(spot.X, y, spot.Z) * CFrame.Angles(0, -a, 0)

	local model = Instance.new("Model")
	model.Name = info.name .. "Rack"
	local n = #info.items
	local width = LOOK.slot * n
	for i = 0, n do
		block("Post", Vector3.new(0.4, 5.2, 0.4), base * CFrame.new(-width / 2 + i * LOOK.slot, 2.6, -0.5), LOOK.darkWood, model)
	end
	block("Board", Vector3.new(width, 3.4, 0.3), base * CFrame.new(0, 3.5, -0.6), LOOK.wood, model)
	block("Shelf", Vector3.new(width, 0.3, 1.6), base * CFrame.new(0, 2.05, 0.45), LOOK.darkWood, model)
	block("Top", Vector3.new(width + 0.6, 0.45, 0.8), base * CFrame.new(0, 5.4, -0.5), LOOK.darkWood, model)
	local header = block("Header", Vector3.new(math.min(width, 9), 1.1, 0.15), base * CFrame.new(0, 6.25, -0.5), LOOK.darkWood, model)
	sign(header, string.upper(info.name), "TEST RACK", LOOK.cream)

	for i, item in info.items do
		local x = -width / 2 + (i - 0.5) * LOOK.slot
		local plaque = block("Plaque" .. item.id, Vector3.new(LOOK.slot - 0.5, 0.8, 0.12), base * CFrame.new(x, 2.35, 1.27), LOOK.darkWood, model)
		sign(plaque, string.upper(item.name), `{#item.clips} CLIPS`, LOOK.cream)
		display(item, base * CFrame.new(x, 3.6, -0.2), model)
		prompt(item, base * CFrame.new(x, 3.4, 1.2), model)
	end
	model.Parent = parent
end

function TestRack.build(): Folder
	local folder = Instance.new("Folder")
	folder.Name = "TestRacks"
	for _, info in TestKit.racks do
		rack(info, folder)
	end
	folder.Parent = Workspace
	return folder
end

function TestRack.init(_registry) end

-- Who the rack lends its long guns to (the same rule as DemoArena's).
local function isTester(player: Player): boolean
	return RunService:IsStudio() or player.UserId == game.CreatorId
end

-- A rack long gun: carry it (it becomes your key 2), or put it back if it
-- is the one you already carry.
local function onPrompt(prompt: ProximityPrompt, player: Player)
	local id = prompt:GetAttribute("TestItem")
	local key = if typeof(id) == "string" then LONG_GUNS[id] else nil
	if key == nil or not prompt:IsDescendantOf(Workspace) or not isTester(player) then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local spot = prompt.Parent
	if root == nil or not root:IsA("BasePart") or spot == nil or not spot:IsA("BasePart") then
		return
	end
	if (root.Position - spot.Position).Magnitude > prompt.MaxActivationDistance + 4 then
		return
	end
	player:SetAttribute("RackLongGun", if player:GetAttribute("RackLongGun") == key then nil else key)
end

function TestRack.start()
	if ENABLED then
		TestRack.build()
		ProximityPromptService.PromptTriggered:Connect(onPrompt)
	end
end

return TestRack
