--!strict
--[[
	Hud: the HUD, as drawn on the HUD plan canvas (user, 2026-12-03: "ok
	build it"; https://claude.ai/artifact/AFMxymk26M2BdYBfnkqAdJ).

	  bottom left    level badge, health, energy, the XP line, status
	                 effects above them (Vitals)
	  bottom centre  the hotbar (Hud.slot), the ammo counter to its right (Ammo)
	  top centre     the compass, the zone chip, the objective (Top)
	  top right      money, SATCHEL and SETTINGS, the tracked quest (Top)

	Phones keep the thumbstick's half clear: vitals, then SATCHEL and
	SETTINGS, at the top left; money, the quest and ammo down the top right.
	On PC and console the whole HUD scales down on screens under 1280 x 720.

	Health, energy and the ammo count are read every frame here (Ammo
	reads the simulation's magazine). Everything else is the server's hud
	bits (Shared/Screens/Hud: Level, Working, StatusEffects, Money, Compass,
	ZoneStatus, TrackedQuest), claimed from ScreenController,
	so a backend's UiBridge.set(player, id, data) lands straight in the HUD.
	In Studio each shows its sample until a backend sends data, and a small
	note in the bottom right corner lists which ones are still samples.

	Other controllers put their own slot in the hotbar and keep driving it:

		local slot = controllers.Hud.slot("Brand", { name = "Brand", key = "Q", order = 5, action = "Brand" })
		slot.setCooldown(left, total); slot.setLit(true); ...

	(call it from start(), after every init). Orders: 1 to 4 are the
	loadout's keys (1 PISTOL and 2 the long gun, LoadoutController; 3 and 4
	kept for the blade and the throwable), then 5 the Brand, 6 DASH. `action` makes tapping the slot
	that input on phones and with a mouse, through the action's Touch
	InputBinding, as the old hotbar slots did. Slots are Ui.Surfaces.slot, so
	their look comes from Ui.Skin.

	Hud owns the DASH slot itself (F; shows the cooldown) and replaces
	Roblox's own health bar.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local BodyStats = require(ReplicatedStorage.Shared.Progression.BodyStats)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Ammo = require(script.Ammo)
local Kit = require(script.Kit)
local Top = require(script.Top)
local Vitals = require(script.Vitals)

local Hud = {}

local REFERENCE = Vector2.new(1280, 720) -- the canvas's screen
local MIN_SCALE = 0.7
local NAMES = { -- for the Studio note
	Level = "Level",
	Working = "Trade",
	StatusEffects = "Effects",
	Money = "Money",
	Compass = "Objective",
	ZoneStatus = "Zone",
	TrackedQuest = "Quest",
}

local localPlayer = Players.LocalPlayer
local phone = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local controllers: any
local gui: ScreenGui
local root: Frame
local uiScale: UIScale
local hotbar: Frame
local vitals: Vitals.Vitals
local top: Top.Top
local ammo: Ammo.Ammo
local dashSlot: any
local sampleNote: TextLabel
local onSamples: { [string]: boolean } = {}

export type SlotSpec = {
	name: string,
	icon: string?,
	key: string?, -- shown on keyboards only
	order: number,
	action: string?, -- Movement input whose Touch binding this slot becomes
}

function Hud.slot(id: string, spec: SlotSpec)
	local slot = Ui.Surfaces.slot(hotbar, {
		name = spec.name,
		icon = spec.icon,
		key = if UserInputService.KeyboardEnabled then spec.key else nil,
		layoutOrder = spec.order,
	})
	slot.button.Name = id .. "Slot"
	if spec.action then
		task.spawn(function()
			local action = Movement.Inputs.waitFor(localPlayer, spec.action :: string, 30)
			local binding = action and action:FindFirstChild("Touch")
			if binding and binding:IsA("InputBinding") then
				binding.UIButton = slot.button
			end
		end)
	end
	return slot
end

-- PC and console: shrink everything together on small windows, never grow.
local function fit()
	local size = gui.AbsoluteSize
	if phone or size.X <= 0 or size.Y <= 0 then
		return
	end
	local s = math.clamp(math.min(size.X / REFERENCE.X, size.Y / REFERENCE.Y), MIN_SCALE, 1)
	uiScale.Scale = s
	root.Size = UDim2.fromScale(1 / s, 1 / s)
end

function Hud.init(registry)
	controllers = registry

	gui = Instance.new("ScreenGui")
	gui.Name = "Hud"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui
	uiScale = Instance.new("UIScale")
	uiScale.Parent = root
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)

	hotbar = Instance.new("Frame")
	hotbar.Name = "Hotbar"
	hotbar.BackgroundTransparency = 1
	hotbar.AnchorPoint = Vector2.new(0.5, 1)
	hotbar.Position = UDim2.new(0.5, 0, 1, -22)
	hotbar.Size = UDim2.fromOffset(0, Ui.Tokens.size.slot.Y + 8)
	hotbar.AutomaticSize = Enum.AutomaticSize.X
	hotbar.Parent = root
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Bottom
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, Ui.Tokens.size.gap + 4)
	list.Parent = hotbar

	vitals = Vitals.build(root, phone)
	top = Top.build(root, phone, {
		openSatchel = function(tab: string?)
			controllers.ScreenController.toggleSatchel(tab)
		end,
	})
	ammo = Ammo.build(root)
	if phone then
		top.buttons.Parent = vitals.root
		top.buttons.LayoutOrder = 3
		ammo.root.Parent = top.right
		ammo.root.LayoutOrder = 4
	else
		ammo.root.AnchorPoint = Vector2.new(0, 1)
	end

	sampleNote = Kit.label(root, "SampleNote", Kit.F.body, 12, Kit.C.textOnInk)
	sampleNote.AnchorPoint = Vector2.new(1, 1)
	sampleNote.Position = UDim2.new(1, -12, 1, -6)
	sampleNote.Visible = false
	Kit.outline(sampleNote)
end

local function noteSamples()
	local names = {}
	for id in onSamples do
		table.insert(names, NAMES[id] or id)
	end
	table.sort(names)
	sampleNote.Visible = #names > 0
	sampleNote.Text = `Sample data, no backend yet: {table.concat(names, ", ")}`
end

-- A hud bit the server fills (Shared/Screens/Hud) drawn by one of the parts.
local function claim(id: string, paint: (any) -> ())
	controllers.ScreenController.claimHud(id, function(data: any, isSample: boolean)
		onSamples[id] = if isSample and data ~= nil then true else nil
		paint(data)
		noteSamples()
	end)
end

local function update()
	local character = localPlayer.Character
	local now = time()
	vitals.update(character, now)
	top.update(os.clock())
	ammo.update(character, now)
	if not phone then
		-- right of the hotbar, whatever number of slots it has
		local half = hotbar.AbsoluteSize.X / 2 / uiScale.Scale
		ammo.root.Position = UDim2.new(0.5, half + 18, 1, -26)
	end
	if character and dashSlot then
		local started = Movement.Dash.startedAt(character)
		local total = Movement.Config.Dash.cooldown * BodyStats.cooldownScale(character) -- Footwork ranks
		local left = if started then math.max(0, started + total - now) else 0
		dashSlot.setCooldown(left, total)
		dashSlot.setLit(Movement.Dash.isActive(character, now))
	end
end

function Hud.start()
	-- The touch DASH button (MovementController) already takes the Dash input
	-- on phones, so this slot shows the cooldown and nothing else.
	dashSlot = Hud.slot("Dash", { name = "Dash", icon = "dash", key = "F", order = 6 })

	claim("Level", vitals.setLevel)
	claim("Working", vitals.setTrade)
	claim("StatusEffects", vitals.setEffects)
	claim("Money", top.setMoney)
	claim("Compass", top.setObjective)
	claim("ZoneStatus", top.setZone)
	claim("TrackedQuest", top.setQuest)
	-- Ammo reads the simulation, not server data; claiming it keeps the placeholder box away.
	controllers.ScreenController.claimHud("Ammo", function() end)

	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	end)
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	fit()
	RunService.RenderStepped:Connect(update)
end

return Hud
