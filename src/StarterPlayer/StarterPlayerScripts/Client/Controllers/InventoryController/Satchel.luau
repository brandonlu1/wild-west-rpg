--!strict
--[[
	Satchel: a plain, working inventory screen, the Inventory tab of the
	Satchel hub (Tab or the gamepad's View button; ScreenController opens
	it). Its look is a stand-in; the real Satchel (tabs, item cards,
	the avatar) comes later and should keep using InventoryController.

	  left   one row per slot: what's worn (and its look). Click to take it off.
	  right  the bag: click an item to wear it, right-click to throw it away
	         (one stack). SORT tidies the bag. In Studio, TEST ITEMS asks the
	         server for a handful of the placeholder items.
	  bottom what the last request said, in words.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Slots = require(ReplicatedStorage.Shared.Inventory).Slots
local Ui = require(script:FindFirstAncestor("Client").Ui)

local Satchel = {}

local Surfaces = Ui.Surfaces
local Tokens = Ui.Tokens

local controller: any
local gui: ScreenGui = nil :: any
local slotList: ScrollingFrame
local bagGrid: ScrollingFrame
local header: TextLabel
local message: TextLabel

local function plainText(parent: Instance, size: number, colour: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = Tokens.font.body
	l.TextSize = size
	l.TextColor3 = colour
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.ZIndex = 3
	l.Parent = parent
	return l
end

local function say(text: string)
	message.Text = text
end

local function ask(op: string, args: { [string]: any })
	controller.request(op, args, function(ok, err)
		say(if ok then "" else controller.describe(err))
	end)
end

local function nameOf(snapshot: any, id: string?): string
	local record = id and snapshot.items[id]
	local def = record and Items[record.key]
	if record == nil then
		return "-"
	end
	local name = if def then def.name else record.key
	return if record.count > 1 then `{name} x{record.count}` else name
end

local function button(parent: Instance, text: string, kind: string, size: Vector2, order: number)
	local b = Surfaces.button(parent, { text = text, kind = kind :: any, size = size, layoutOrder = order })
	b.label.TextScaled = true
	b.label.TextWrapped = true
	return b
end

local function clear(frame: Instance)
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function rebuild(snapshot: any)
	if snapshot == nil then
		return
	end
	clear(slotList)
	clear(bagGrid)

	local order = 0
	for _, slot in Slots.order do
		local info = Slots.info[slot]
		order += 1
		local worn = snapshot.equipped[slot]
		local b = button(slotList, `{info.label}: {nameOf(snapshot, worn)}`, "secondary", Vector2.new(210, 30), order)
		if worn then
			b.button.Activated:Connect(function()
				ask("unequip", { slot = slot })
			end)
		end
		local look = snapshot.looks[slot]
		if look then
			order += 1
			local l = button(slotList, `{info.label} look: {nameOf(snapshot, look)}`, "secondary", Vector2.new(210, 26), order)
			l.button.Activated:Connect(function()
				ask("unequip", { slot = slot, look = true })
			end)
		end
	end

	for i, id in snapshot.bag do
		local record = snapshot.items[id]
		local def = record and Items[record.key]
		local kind = if def and def.slot then "primary" else "secondary"
		local b = button(bagGrid, nameOf(snapshot, id), kind, Vector2.new(120, 40), i)
		b.button.Activated:Connect(function()
			if def and def.slot then
				ask("equip", { id = id })
			end
		end)
		b.button.MouseButton2Click:Connect(function()
			ask("discard", { id = id })
		end)
	end

	local waiting = if snapshot.overflow > 0 then `   +{snapshot.overflow} waiting for room` else ""
	header.Text = `Bag {#snapshot.bag}/{snapshot.capacity}{waiting}     Health +{snapshot.stats.maxHealth}   Armor {snapshot.stats.armor}`
end

local closedListeners: { () -> () } = {}

local function setOpen(on: boolean)
	if gui == nil or gui.Enabled == on then
		return
	end
	gui.Enabled = on
	if on then
		rebuild(controller.get())
	end
end

-- The panel's own X: closes it and tells the Satchel hub (ScreenController).
local function closedByPlayer()
	setOpen(false)
	for _, fn in closedListeners do
		task.spawn(fn)
	end
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "Satchel"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 10
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	local panel = Surfaces.panel(gui, { title = "Satchel", size = Vector2.new(680, 440) })
	panel.close.Modal = true -- frees the mouse while open (aiming locks it to the centre)
	panel.close.Activated:Connect(closedByPlayer)
	local content = panel.content

	-- Scrolls when the slot rows and worn looks outgrow the panel.
	slotList = Instance.new("ScrollingFrame")
	slotList.Name = "Slots"
	slotList.BackgroundTransparency = 1
	slotList.BorderSizePixel = 0
	slotList.Position = UDim2.fromOffset(0, 14)
	slotList.Size = UDim2.new(0, 214, 1, -14)
	slotList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	slotList.CanvasSize = UDim2.new()
	slotList.ScrollBarThickness = 4
	slotList.Parent = content
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 6)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = slotList

	header = plainText(content, 14, Tokens.colour.ink)
	header.Position = UDim2.fromOffset(232, 12)
	header.Size = UDim2.new(1, -232, 0, 20)

	bagGrid = Instance.new("ScrollingFrame")
	bagGrid.Name = "Bag"
	bagGrid.BackgroundTransparency = 1
	bagGrid.BorderSizePixel = 0
	bagGrid.Position = UDim2.fromOffset(232, 38)
	bagGrid.Size = UDim2.new(1, -232, 1, -100)
	bagGrid.AutomaticCanvasSize = Enum.AutomaticSize.Y
	bagGrid.CanvasSize = UDim2.new()
	bagGrid.ScrollBarThickness = 6
	bagGrid.ScrollBarImageColor3 = Tokens.colour.leather
	bagGrid.ZIndex = 3
	bagGrid.Parent = content
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(120, 40)
	grid.CellPadding = UDim2.fromOffset(8, 10)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = bagGrid
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingLeft = UDim.new(0, 4)
	pad.Parent = bagGrid

	local row = Instance.new("Frame")
	row.Name = "Actions"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0, 1)
	row.Position = UDim2.new(0, 232, 1, -18)
	row.Size = UDim2.new(1, -232, 0, 40)
	row.Parent = content
	local rowList = Instance.new("UIListLayout")
	rowList.FillDirection = Enum.FillDirection.Horizontal
	rowList.Padding = UDim.new(0, 10)
	rowList.SortOrder = Enum.SortOrder.LayoutOrder
	rowList.Parent = row
	button(row, "Sort", "secondary", Vector2.new(100, 36), 1).button.Activated:Connect(function()
		ask("sort", {})
	end)
	if RunService:IsStudio() then
		button(row, "Test items", "secondary", Vector2.new(130, 36), 2).button.Activated:Connect(function()
			for key, count in { TrailDuster = 1, LuckyHorseshoe = 1, BlackStetson = 1, SilverOre = 75, StarsteelShard = 3 } do
				ask("devGrant", { key = key, count = count })
			end
		end)
	end

	message = plainText(content, 13, Tokens.colour.emberDeep)
	message.AnchorPoint = Vector2.new(0, 1)
	message.Position = UDim2.new(0, 0, 1, 4)
	message.Size = UDim2.new(1, 0, 0, 18)
	message.Text = "Click to wear or take off. Right-click a bag item to throw it away."

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function Satchel.start(inventoryController: any)
	controller = inventoryController
	build()
	controller.onChanged(function(snapshot)
		if gui.Enabled then
			rebuild(snapshot)
		end
	end)
end

-- The Satchel hub (ScreenController) owns Tab and shows this as its
-- Inventory tab.
function Satchel.setOpen(on: boolean)
	setOpen(on)
end

function Satchel.isOpen(): boolean
	return gui ~= nil and gui.Enabled
end

function Satchel.onClosed(fn: () -> ())
	table.insert(closedListeners, fn)
end

return Satchel
