--[[
	BrandController (client)
	The look of a Brand, the ultimate (Shared.Tables.Brands), and its slot on
	the hotbar. Whether and when a Brand goes off is decided in
	Shared.Movement.Brand inside the simulation; who it hits is decided on the
	server (BrandService). This only draws, for every player's character and
	for every NPC that can use one (models the server tags Brands.USER_TAG:
	the gunslingers).

	Architecture: A shot is fired.
	Network: listens to Results ("brandShot")

	  Spray    while any character is in its Brand's spin, each shot leaves the
	           pistol whose turn it is (right first), level and straight out
	           from the body: a tracer out to the Brand's radius and a muzzle
	           flash. Worked out here from the character's attributes, the
	           same arithmetic the server uses, so nothing is sent for it.
	  Tracers  Results "brandShot" lists the targets a shot really reached;
	           a tracer goes from that pistol to each.
	  Art      the wind, dust, ring and light around the character: the
	           DustDevilArt module inside this one. Deadeye's rifle, charge
	           sigil and beam: DeadeyeArt (no spray: it fires no pistols).
	           Hailstorm's gatling, upward spray, rain and warning ring:
	           HailstormArt (no pistol spray either).
	  Slot     "Q <BRAND NAME>" beside the pistol slot: gold while the Brand
	           is under way, dark with the seconds left while it cools down.
	           On phones (and with a mouse) tapping it is the Brand input,
	           through its Touch binding.

	Art direction for Brands (user, 2026-11-30): flat anime colours, light
	that cuts off instead of fading, and everything kept moving. The tracers
	here are the flat kind (solid bands, no see-through tail), and the shots
	carry no blink of light: at ten a second that would be a strobe.

	Your own FOV punch at lift-off is with the other camera punches, in
	MovementController.

	To build:
	  [ ] Each Brand's own colour and burning sigil; a one-second camera shot for Legendaries (Anime look page)
	  [ ] Sounds
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)
local DeadeyeArt = require(script.DeadeyeArt)
local DustDevilArt = require(script.DustDevilArt)
local HailstormArt = require(script.HailstormArt)

local BrandController = {}

BrandController.Needs = { "EffectsHud" }

local Config = Movement.Config
local Look = Config.BrandLook
local localPlayer = Players.LocalPlayer

local CREAM = Color3.fromRGB(245, 232, 210)
local GOLD = Color3.fromRGB(232, 190, 110)
local DARK = Color3.fromRGB(30, 22, 16)

-- The tip of a pistol's barrel in grip space (GunProp.build).
local BARREL_TIP = CFrame.new(0, 0.33, -1.3)
local LATE = 0.15 -- a shot noticed later than this (a character just streamed in) isn't drawn
local MOST_TRACERS = 6 -- tracers to targets drawn for one shot
local LEVEL_DIP = -0.12 -- the spray tips this far below level (it is fired from the air)

local controllers -- every other controller, by name (set in init)
-- One per character: the use being drawn, and how many of its shots are done.
local uses: { [Model]: { started: number, drawn: number } } = setmetatable({}, { __mode = "k" }) :: any

local slot: TextButton? = nil
local slotStroke: UIStroke? = nil
local slotName: TextLabel? = nil
local slotShade: Frame? = nil
local slotCount: TextLabel? = nil

function BrandController.init(registry)
	controllers = registry
end

-- The pistol that fires shot number `shot` (1 is the first): right, left, right...
local function pistol(character: Model, shot: number): BasePart?
	local prop = character:FindFirstChild(if shot % 2 == 1 then "GunProp" else "GunPropLeft")
	if prop and prop:IsA("Model") then
		return prop.PrimaryPart
	end
	return nil
end

-- One shot of the spray: from the barrel's tip, as far as the Brand reaches.
-- It flies level, the way the barrel points across the ground (the pistol
-- itself is kicking up with the recoil, and a spray into the sky reads wrong).
local function spray(character: Model, shot: number, reach: number)
	local handle = pistol(character, shot)
	if handle == nil then
		return
	end
	local muzzle = (handle.CFrame * BARREL_TIP).Position
	local barrel = handle.CFrame.LookVector
	local level = Vector3.new(barrel.X, 0, barrel.Z)
	if level.Magnitude < 0.2 then
		return -- pointing straight up or down (the clip hasn't come in yet)
	end
	local along = (level.Unit + Vector3.new(0, LEVEL_DIP, 0)).Unit
	controllers.EffectsHud.bullet(muzzle, along * Look.tracerSpeed, 0, reach / Look.tracerSpeed, character, nil, true)
	controllers.EffectsHud.muzzleFlash(muzzle, along, handle, false)
end

-- Everyone who can use a Brand right now: each player's character, and each
-- NPC model the server has tagged (Brands.USER_TAG). `owner` is where its
-- "Power" attribute lives: the Player, or the NPC's model.
local function brandUsers(): { DustDevilArt.User }
	local list: { DustDevilArt.User } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, { character = player.Character, owner = player })
		end
	end
	for _, model in CollectionService:GetTagged(Brands.USER_TAG) do
		if model:IsA("Model") and model:IsDescendantOf(Workspace) then
			table.insert(list, { character = model, owner = model })
		end
	end
	return list
end

local function drawSprays(users: { DustDevilArt.User })
	local now = time()
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		if brand == nil or started == nil or brand.kind ~= "spin" then
			continue
		end
		local use = uses[character]
		if use == nil or use.started ~= started then
			use = { started = started, drawn = 0 }
			uses[character] = use
		end
		local total = Brands.shots(brand)
		if use.drawn >= total then
			continue
		end
		local spinning = now - started - brand.riseSeconds
		local due = if spinning < 0 then 0 else math.min(total, math.floor(spinning / brand.shotEvery) + 1)
		local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
		while use.drawn < due do
			use.drawn += 1
			local firedAt = started + brand.riseSeconds + (use.drawn - 1) * brand.shotEvery
			if now - firedAt < LATE then
				spray(character, use.drawn, reach)
			end
		end
	end
end

local function onResult(result: any)
	if typeof(result) ~= "table" or result.kind ~= "brandShot" then
		return
	end
	-- A player's names the player; an NPC's sends its model.
	local shooter = if typeof(result.shooter) == "number" then Players:GetPlayerByUserId(result.shooter) else nil
	local character = shooter and shooter.Character
	if character == nil and typeof(result.model) == "Instance" and result.model:IsA("Model") then
		character = result.model
	end
	if character == nil or typeof(result.targets) ~= "table" or typeof(result.shot) ~= "number" then
		return
	end
	local handle = pistol(character, result.shot)
	if handle == nil then
		return
	end
	local muzzle = (handle.CFrame * BARREL_TIP).Position
	for index, point in result.targets do
		if index > MOST_TRACERS then
			break
		end
		if typeof(point) == "Vector3" then
			local away = point - muzzle
			if away.Magnitude > 1 then
				local velocity = away.Unit * Look.tracerSpeed
				controllers.EffectsHud.bullet(muzzle, velocity, 0, away.Magnitude / Look.tracerSpeed, character, nil, true)
			end
		end
	end
end

-- The hotbar slot ------------------------------------------------------------

local function label(name: string, size: number, position: UDim2, anchor: Vector2, parent: Instance): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Text = ""
	l.TextColor3 = CREAM
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.AnchorPoint = anchor
	l.Position = position
	l.Size = UDim2.new(1, -8, 0, size + 4)
	l.TextXAlignment = if anchor.X == 0 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
	l.ZIndex = 3
	l.Parent = parent
	return l
end

local function makeSlot()
	local gui = Instance.new("ScreenGui")
	gui.Name = "BrandSlot"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4

	-- To the right of LoadoutController's pistol slot (84 wide, centred).
	local button = Instance.new("TextButton")
	button.Name = "BrandSlot"
	button.AnchorPoint = Vector2.new(0, 1)
	button.Position = UDim2.new(0.5, 52, 1, -14)
	button.Size = UDim2.fromOffset(112, 60)
	button.BackgroundColor3 = Color3.fromRGB(60, 42, 30)
	button.BackgroundTransparency = 0.2
	button.Text = ""
	button.AutoButtonColor = false
	button.Visible = false
	button.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = button

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = DARK
	stroke.Thickness = 2
	stroke.Parent = button

	-- The cooldown: a dark shade over the slot with the seconds left.
	local shade = Instance.new("Frame")
	shade.Name = "Cooldown"
	shade.BackgroundColor3 = DARK
	shade.BackgroundTransparency = 0.35
	shade.BorderSizePixel = 0
	shade.Size = UDim2.fromScale(1, 1)
	shade.ZIndex = 2
	shade.Visible = false
	shade.Parent = button
	local shadeCorner = Instance.new("UICorner")
	shadeCorner.CornerRadius = UDim.new(0, 8)
	shadeCorner.Parent = shade

	if UserInputService.KeyboardEnabled then
		label("Key", 13, UDim2.fromOffset(7, 4), Vector2.new(0, 0), button).Text = "Q"
	end
	slotName = label("Name", 13, UDim2.new(0.5, 0, 1, -8), Vector2.new(0.5, 1), button)
	local count = label("Seconds", 20, UDim2.new(0.5, 0, 0.5, -4), Vector2.new(0.5, 0.5), button)
	count.Visible = false

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	slot, slotStroke, slotShade, slotCount = button, stroke, shade, count

	local action = Movement.Inputs.waitFor(localPlayer, "Brand", 30)
	local binding = action and action:FindFirstChild("Touch")
	if binding and binding:IsA("InputBinding") then
		binding.UIButton = button
	end
end

local function updateSlot()
	if slot == nil or slotStroke == nil or slotName == nil or slotShade == nil or slotCount == nil then
		return
	end
	local character = localPlayer.Character
	local brand = character and Movement.Brand.of(character)
	if character == nil or brand == nil then
		slot.Visible = false
		return
	end
	slot.Visible = true
	local name = string.upper(brand.name)
	if slotName.Text ~= name then
		slotName.Text = name
	end

	local now = time()
	local active = Movement.Brand.isActive(character, now)
	local left = if active then 0 else Movement.Brand.cooldownLeft(character, now)
	slotStroke.Color = if active then GOLD else DARK
	slotStroke.Thickness = if active then 3 else 2
	slotShade.Visible = left > 0
	slotCount.Visible = left > 0
	if left > 0 then
		slotCount.Text = if left >= 10 then tostring(math.ceil(left)) else string.format("%.1f", left)
	end
end

function BrandController.start()
	HailstormArt.setEffects(controllers.EffectsHud)
	task.spawn(makeSlot)
	Net.listen("Results", onResult)
	RunService.RenderStepped:Connect(function(dt)
		local users = brandUsers()
		drawSprays(users)
		-- EffectsHud makes Workspace.Effects as it starts; until then, the workspace.
		DustDevilArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		DeadeyeArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		HailstormArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		updateSlot()
	end)
end

return BrandController
