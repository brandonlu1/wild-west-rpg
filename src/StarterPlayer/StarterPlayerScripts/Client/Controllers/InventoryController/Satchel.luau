--!strict
--[[
	Satchel: a plain, working inventory page, the Inventory tab of the
	menu shell (Tab or the gamepad's View button; ScreenController opens it
	and mounts this page in the shell). Its layout is a stand-in; the real
	Satchel (item cards, the avatar) comes later and should keep using
	InventoryController.

	  left   one row per slot: what's worn (and its look). Click to take it off.
	  right  the bag: click an item to wear it, right-click to throw it away
	         (one stack). SORT tidies the bag. In Studio, TEST ITEMS asks the
	         server for a handful of the placeholder items.
	  bottom what the last request said, in words.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Slots = require(ReplicatedStorage.Shared.Inventory).Slots
local Ui = require(script:FindFirstAncestor("Client").Ui)

local Satchel = {}

local Glass = Ui.Glass
local C = Glass.C

local SLOT_COLUMN = 232 -- the worn-slot list's width, gap included
local SLOT_ROW = Vector2.new(220, 32)
local LOOK_ROW = Vector2.new(220, 28)
local BAG_CELL = Vector2.new(132, 40)
local HINT = "Click to wear or take off. Right-click a bag item to throw it away."

local controller: any
local page: Frame? = nil
local slotList: ScrollingFrame
local bagGrid: ScrollingFrame
local header: TextLabel
local message: TextLabel

local function say(text: string, bad: boolean)
	message.Text = text
	message.TextColor3 = if bad then C.warn else C.toneLight
end

local function ask(op: string, args: { [string]: any })
	controller.request(op, args, function(ok, err)
		if ok then
			say(HINT, false)
		else
			say(controller.describe(err), true)
		end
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
		local b = Glass.button(slotList, `{info.label}: {nameOf(snapshot, worn)}`, "secondary", SLOT_ROW, order)
		if worn then
			b.button.Activated:Connect(function()
				ask("unequip", { slot = slot })
			end)
		end
		local look = snapshot.looks[slot]
		if look then
			order += 1
			local l = Glass.button(slotList, `{info.label} look: {nameOf(snapshot, look)}`, "secondary", LOOK_ROW, order)
			l.button.Activated:Connect(function()
				ask("unequip", { slot = slot, look = true })
			end)
		end
	end

	for i, id in snapshot.bag do
		local record = snapshot.items[id]
		local def = record and Items[record.key]
		local kind = if def and def.slot then "primary" else "secondary"
		local b = Glass.button(bagGrid, nameOf(snapshot, id), kind, BAG_CELL, i)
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

local function scroller(parent: Instance, name: string, bar: number): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.Name = name
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.CanvasSize = UDim2.new()
	s.ScrollBarThickness = bar
	s.ScrollBarImageColor3 = C.silver
	s.ScrollBarImageTransparency = 0.4
	s.Parent = parent
	-- Room for the buttons' glow, which the scroller would otherwise clip.
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = s
	return s
end

local function build(parent: Frame): Frame
	local root = Instance.new("Frame")
	root.Name = "Inventory"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false

	-- Scrolls when the slot rows and worn looks outgrow the page.
	slotList = scroller(root, "Slots", 4)
	slotList.Size = UDim2.new(0, SLOT_COLUMN, 1, -26)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = slotList

	header = Glass.text(root, "Header", { font = Glass.F.semibold, size = 15, colour = C.text, alignX = Enum.TextXAlignment.Left }).label
	header.Position = UDim2.fromOffset(SLOT_COLUMN + 12, 0)
	header.Size = UDim2.new(1, -SLOT_COLUMN - 12, 0, 24)

	bagGrid = scroller(root, "Bag", 6)
	bagGrid.Position = UDim2.fromOffset(SLOT_COLUMN + 6, 30)
	bagGrid.Size = UDim2.new(1, -SLOT_COLUMN - 6, 1, -30 - 26 - 48)
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(BAG_CELL.X, BAG_CELL.Y)
	grid.CellPadding = UDim2.fromOffset(10, 12)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = bagGrid

	local row = Instance.new("Frame")
	row.Name = "Actions"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0, 1)
	row.Position = UDim2.new(0, SLOT_COLUMN + 12, 1, -30)
	row.Size = UDim2.new(1, -SLOT_COLUMN - 12, 0, 40)
	row.Parent = root
	local rowList = Instance.new("UIListLayout")
	rowList.FillDirection = Enum.FillDirection.Horizontal
	rowList.VerticalAlignment = Enum.VerticalAlignment.Center
	rowList.Padding = UDim.new(0, 12)
	rowList.SortOrder = Enum.SortOrder.LayoutOrder
	rowList.Parent = row
	Glass.button(row, "Sort", "secondary", Vector2.new(104, 34), 1).button.Activated:Connect(function()
		ask("sort", {})
	end)
	if RunService:IsStudio() then
		Glass.button(row, "Test items", "secondary", Vector2.new(132, 34), 2).button.Activated:Connect(function()
			for key, count in { TrailDuster = 1, LuckyHorseshoe = 1, BlackStetson = 1, SilverOre = 75, StarsteelShard = 3 } do
				ask("devGrant", { key = key, count = count })
			end
		end)
	end

	message = Glass.text(root, "Message", { font = Glass.F.body, size = 13, colour = C.toneLight, alignX = Enum.TextXAlignment.Left }).label
	message.AnchorPoint = Vector2.new(0, 1)
	message.Position = UDim2.fromScale(0, 1)
	message.Size = UDim2.new(1, 0, 0, 20)
	message.TextTruncate = Enum.TextTruncate.AtEnd
	say(HINT, false)

	root.Parent = parent
	return root
end

function Satchel.bind(inventoryController: any)
	controller = inventoryController
	controller.onChanged(function(snapshot)
		if page and page.Visible then
			rebuild(snapshot)
		end
	end)
end

-- Builds the page into the menu shell's content area; once.
function Satchel.mount(parent: Frame)
	assert(controller, "Satchel.mount before Satchel.bind")
	if page then
		assert(page.Parent == parent, "Satchel is already mounted somewhere else")
		return
	end
	page = build(parent)
end

-- The menu shell (ScreenController) owns Tab and shows this as its Inventory tab.
function Satchel.setOpen(on: boolean)
	local p = page
	assert(p, "Satchel.setOpen before Satchel.mount")
	if p.Visible == on then
		return
	end
	p.Visible = on
	if on then
		rebuild(controller.get())
	end
end

function Satchel.isOpen(): boolean
	return page ~= nil and (page :: Frame).Visible
end

return Satchel
