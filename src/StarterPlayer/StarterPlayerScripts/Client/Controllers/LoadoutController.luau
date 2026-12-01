--[[
	LoadoutController (client)
	Bare hands or pistols, the hotbar way Roblox anime RPGs do it. Whether a
	character is armed is decided in Shared.Movement (Equip) inside the
	simulation; this only draws it.

	  Hotbar  one slot at the bottom of the screen, "1 PISTOLS", lit while the
	          pistols are out. On phones (and with a mouse) tapping it is the
	          Equip input, through its Touch binding.
	  Props   every character's pistols show in the hands or in the hip
	          holsters (GunProp.show), switching when the hands reach the grips
	          in the draw and holster clips.

	To build:
	  [ ] More slots as the Gear system adds weapons (Tables.Guns, Inventory)
	  [ ] A bare-hands moveset (punches) for slot 0
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Movement = require(ReplicatedStorage.Shared.Movement)

local LoadoutController = {}

local localPlayer = Players.LocalPlayer

local CREAM = Color3.fromRGB(245, 232, 210)
local GOLD = Color3.fromRGB(232, 190, 110)
local DARK = Color3.fromRGB(30, 22, 16)

local slotStroke: UIStroke? = nil
local slotLit: boolean? = nil

local function label(name: string, text: string, size: number, position: UDim2, anchor: Vector2, parent: Instance)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextColor3 = CREAM
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.AnchorPoint = anchor
	l.Position = position
	l.Size = UDim2.fromOffset(70, size + 4)
	l.TextXAlignment = if anchor.X == 0 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
	l.Parent = parent
	return l
end

local function makeHotbar()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Hotbar"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4

	local slot = Instance.new("TextButton")
	slot.Name = "PistolsSlot"
	slot.AnchorPoint = Vector2.new(0.5, 1)
	slot.Position = UDim2.new(0.5, 0, 1, -14)
	slot.Size = UDim2.fromOffset(84, 60)
	slot.BackgroundColor3 = Color3.fromRGB(60, 42, 30)
	slot.BackgroundTransparency = 0.2
	slot.Text = ""
	slot.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = slot

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = DARK
	stroke.Thickness = 2
	stroke.Parent = slot
	slotStroke = stroke

	if UserInputService.KeyboardEnabled then
		label("Key", "1", 13, UDim2.fromOffset(7, 4), Vector2.new(0, 0), slot)
	end
	local name = if Movement.Config.Equip.pistols == 2 then "PISTOLS" else "PISTOL"
	label("Name", name, 13, UDim2.new(0.5, 0, 1, -8), Vector2.new(0.5, 1), slot)

	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	local action = Movement.Inputs.waitFor(localPlayer, "Equip", 30)
	local binding = action and action:FindFirstChild("Touch")
	if binding and binding:IsA("InputBinding") then
		binding.UIButton = slot
	end
end

local function update()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			-- A spin Brand (Dust Devil) under way has both pistols out, drawn or
			-- not; a beam or barrage Brand (Deadeye, Hailstorm) holsters them, its
			-- hands are on the rifle or the gatling.
			local branded = Movement.Brand.gunsOut(character, now)
			local brand = Movement.Brand.of(character)
			local beaming = brand ~= nil
				and (brand.kind == "beam" or brand.kind == "barrage")
				and Movement.Brand.isActive(character, now)
			Movement.GunProp.show(character, not beaming and (branded or Movement.Equip.gunsInHands(character, now)), branded)
		end
	end

	local character = localPlayer.Character
	local lit = character ~= nil and Movement.Equip.isArmed(character)
	if slotStroke and lit ~= slotLit then
		slotLit = lit
		slotStroke.Color = if lit then GOLD else DARK
		slotStroke.Thickness = if lit then 3 else 2
	end
end

function LoadoutController.init(_registry) end

function LoadoutController.start()
	task.spawn(makeHotbar)
	RunService.RenderStepped:Connect(update)
end

return LoadoutController
