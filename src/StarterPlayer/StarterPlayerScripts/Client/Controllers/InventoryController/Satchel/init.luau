--!strict
--[[
	Satchel: the inventory page, the Inventory tab of the menu shell (B, Tab
	or the gamepad's View button; ScreenController opens it and mounts this page
	in the shell). It draws what InventoryController holds and asks it for
	changes; the server decides.

	  left   search, SORT, how full the bag is, and the bag as a grid
	  right  the character (drag to turn) between the worn slots, and what
	         the gear adds
	  card   what is picked: its stats against what's worn, and EQUIP or
	         TAKE OFF, LOCK, DROP (asks twice). Two quick clicks on a bag
	         item wear it straight away.

	A click on a worn slot also narrows the bag to what fits it. In Studio,
	TEST ITEMS asks the server for a handful of the placeholder items.

	  Satchel.bind(controller), mount(parent), setOpen(on), isOpen()
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Inventory = require(ReplicatedStorage.Shared.Inventory)
local Browse = require(ReplicatedStorage.Shared.Inventory.Browse)
local Model = require(ReplicatedStorage.Shared.Inventory.Model)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Avatar = require(script.Avatar)
local Card = require(script.Card)
local ItemIcons = require(script:FindFirstAncestor("Client").Ui.ItemIcons)
local Tile = require(script:FindFirstAncestor("Client").Ui.Glass.Tile) -- for its types too
local Layouts = require(script.Layout)

local Satchel = {}

local Slots = Inventory.Slots
local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local DOUBLE_CLICK_SECONDS = 0.3
local MESSAGE_SECONDS = 3
local TURN_STEP = math.rad(45)
local HOTBAR_KEYS: { [string]: string } = { Sidearm = "1", LongGun = "2" }
local TEST_ITEMS = {
	TrailDuster = 1,
	LuckyHorseshoe = 1,
	BlackStetson = 1,
	WorkGloves = 1,
	SilverOre = 75,
	StarsteelShard = 3,
}

-- What is picked: a bag item, or a worn slot (which may be empty).
type Picked = { id: string?, slot: string? }

type Page = {
	root: Frame,
	setOpen: (on: boolean) -> (),
}

local controller: any
local mounted: Page? = nil

local function rarityColour(def: any?): Color3?
	return def and (Ui.Tokens.colour :: any)[def.rarity]
end

local function playerLevel(): number
	return (Players.LocalPlayer:GetAttribute("Level") :: number?) or 1
end

local function pips(def: any?): number
	return def and Tile.RARITY_PIPS[def.rarity] or 0
end

local function build(parent: Frame): Page
	local layout = Layouts[Ui.HudLayout.current().name]
	assert(layout, "Satchel: no layout for this screen")
	local phone = layout.doll.slot < 72

	local picked: Picked? = nil
	local dropArmed: string? = nil
	local lastClick = { id = "", at = 0 }
	local messageTurn = 0
	local refresh: () -> ()

	local root = Instance.new("Frame")
	root.Name = "Inventory"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false

	local function at(item: GuiObject, box: Layouts.Box)
		item.Position = UDim2.fromOffset(box.x, box.y)
		item.Size = UDim2.fromOffset(box.w, box.h)
	end

	local function label(owner: Instance, name: string, font: Font, size: number, colour: Color3, alignX: Enum.TextXAlignment?)
		return Core.text(owner, name, { font = font, size = size, colour = colour, alignX = alignX, z = 3 })
	end

	---------------------------------------------------------------- message

	local message = Core.plate(root, "Message", { radius = 10, glass = 0.9, glow = false, z = 30 })
	message.root.AnchorPoint = Vector2.new(0.5, 1)
	message.root.Position = UDim2.fromOffset(layout.grid.box.x + layout.grid.box.w / 2, layout.grid.box.y + layout.grid.box.h)
	message.root.Size = UDim2.fromOffset(math.min(420, layout.grid.box.w), if phone then 26 else 36)
	message.root.Visible = false
	local messageText = label(message.root, "Text", F.semibold, if phone then 11 else 14, C.warn)
	messageText.label.Size = UDim2.new(1, -16, 1, 0)
	messageText.label.Position = UDim2.fromOffset(8, 0)
	messageText.label.TextTruncate = Enum.TextTruncate.AtEnd

	local function say(text: string)
		messageTurn += 1
		local turn = messageTurn
		messageText.set(text)
		message.root.Visible = true
		task.delay(MESSAGE_SECONDS, function()
			if turn == messageTurn then
				message.root.Visible = false
			end
		end)
	end

	local function ask(op: string, args: { [string]: any })
		controller.request(op, args, function(ok, err)
			if not ok then
				say(controller.describe(err))
			end
		end)
	end

	---------------------------------------------------------------- toolbar

	local bar = layout.toolbar

	local searchPlate = Core.plate(root, "Search", { radius = 12, glass = 0.4, glow = false, z = 2 })
	at(searchPlate.root, bar.search)
	local glass = Core.icon(searchPlate.root, "search", if phone then 18 else 22, C.toneLight, 2)
	glass.Position = UDim2.new(0, if phone then 20 else 26, 0.5, 0)
	local search = Instance.new("TextBox")
	search.Name = "Query"
	search.BackgroundTransparency = 1
	search.ClearTextOnFocus = false
	search.FontFace = F.body
	search.TextSize = if phone then 14 else 17
	search.TextColor3 = C.text
	search.PlaceholderText = "Search"
	search.PlaceholderColor3 = C.toneLight
	search.Text = ""
	search.TextXAlignment = Enum.TextXAlignment.Left
	search.Position = UDim2.fromOffset(if phone then 36 else 46, 0)
	search.Size = UDim2.new(1, if phone then -44 else -58, 1, 0)
	search.ZIndex = 3
	search.Parent = searchPlate.root

	local sortSize = Vector2.new(bar.sort.w, bar.sort.h)
	local sort = Glass.button(root, if bar.sortLabel then "SORT" else "", "secondary", sortSize, 0)
	at(sort.root, bar.sort)
	if not bar.sortLabel then
		Core.icon(sort.root, "sort", 22, C.toneLight, 2)
	end
	sort.button.Activated:Connect(function()
		ask("sort", {})
	end)

	-- The slot the bag is narrowed to; clicking it shows the whole bag again.
	local filterBox = if bar.filter.w > 0 then bar.filter else bar.search
	local filter = Glass.button(root, "", "primary", Vector2.new(filterBox.w, filterBox.h), 0)
	at(filter.root, filterBox)
	filter.root.ZIndex = 4
	filter.button.Activated:Connect(function()
		picked = nil
		refresh()
	end)

	if bar.test and RunService:IsStudio() then
		local test = Glass.button(root, "TEST ITEMS", "secondary", Vector2.new(bar.test.w, bar.test.h), 0)
		at(test.root, bar.test)
		test.button.Activated:Connect(function()
			for key, count in TEST_ITEMS do
				ask("devGrant", { key = key, count = count })
			end
		end)
	end

	local chip = Core.plate(root, "Count", { radius = 12, glass = 0.4, glow = false, z = 2 })
	at(chip.root, bar.chip)
	local bagIcon = Core.icon(chip.root, "inventory", if phone then 18 else 24, C.silverHi, 2)
	bagIcon.Position = UDim2.new(0, if phone then 18 else 28, 0.5, 0)
	local chipText = label(chip.root, "Text", F.semibold, if phone then 13 else 16, C.text, Enum.TextXAlignment.Left)
	chipText.label.Position = UDim2.fromOffset(if phone then 34 else 52, 0)
	chipText.label.Size = UDim2.new(1, if phone then -38 else -58, 1, 0)
	chipText.label.TextTruncate = Enum.TextTruncate.AtEnd

	---------------------------------------------------------------- grid

	local grid = layout.grid
	local pad = if phone then 4 else 8 -- room for a tile's glow and hover, which a scroller clips
	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Bag"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.ScrollBarThickness = if phone then 3 else 5
	scroller.ScrollBarImageColor3 = C.silver
	scroller.ScrollBarImageTransparency = 0.4
	scroller.Position = UDim2.fromOffset(grid.box.x - pad, grid.box.y - pad)
	scroller.Size = UDim2.fromOffset(grid.box.w + 2 * pad, grid.box.h + 2 * pad)
	scroller.ZIndex = 2
	scroller.Parent = root

	local nothing = label(root, "Nothing", F.body, if phone then 13 else 16, C.toneLight)
	at(nothing.label, { x = grid.box.x, y = grid.box.y, w = grid.box.w, h = grid.cell })

	local cells: { Tile.Tile } = {}
	local cellIds: { string } = {}

	local function clickItem(id: string)
		local now = os.clock()
		local twice = lastClick.id == id and now - lastClick.at <= DOUBLE_CLICK_SECONDS
		lastClick = { id = id, at = if twice then 0 else now }
		local record = controller.get().items[id]
		local def = record and Items[record.key]
		if twice and def and def.slot then
			picked = nil
			ask("equip", { id = id })
		else
			picked = { id = id, slot = picked and picked.slot }
		end
		dropArmed = nil
		refresh()
	end

	local function cell(i: number): Tile.Tile
		local tile = cells[i]
		if tile == nil then
			tile = Tile.new(scroller, grid.cell, grid.radius)
			local step = grid.cell + grid.gap
			local column, row = (i - 1) % grid.cols, math.floor((i - 1) / grid.cols)
			tile.root.Position = UDim2.fromOffset(pad + column * step + grid.cell / 2, pad + row * step + grid.cell / 2)
			tile.pressed(function()
				clickItem(cellIds[i])
			end)
			cells[i] = tile
		end
		return tile
	end

	local function itemView(snapshot: any, id: string): Tile.View
		local record = snapshot.items[id]
		local def = Items[record.key]
		local icon, tint = ItemIcons.of(record.key, def)
		local need = if def and def.slot then Model.levelNeeded(def, Slots.info[def.slot]) else 1
		local short = need > playerLevel()
		return {
			kind = "item",
			icon = icon,
			tint = tint,
			rarity = rarityColour(def),
			pips = pips(def),
			count = if record.count > 1 then tostring(record.count) else nil,
			note = if short then `Lv {need}` else nil,
			noteBad = short,
			locked = snapshot.locked[id] == true,
			selected = picked ~= nil and picked.id == id,
		}
	end

	---------------------------------------------------------------- doll

	local doll = layout.doll
	local dollFrame = Core.frame(root, "Doll", 2)
	dollFrame.Position = UDim2.fromOffset(doll.x, 0)
	dollFrame.Size = UDim2.new(1, -doll.x, 1, 0)

	local avatar = Avatar.new(dollFrame, doll.avatar)

	local turns = doll.turns
	if turns then
		local middle = doll.avatar.x + doll.avatar.w / 2
		for _, side in { { icon = "left", x = -turns.size - 8, by = -TURN_STEP }, { icon = "right", x = 8, by = TURN_STEP } } do
			local button = Glass.button(dollFrame, "", "secondary", Vector2.new(turns.size, turns.size), 0)
			button.root.Position = UDim2.fromOffset(middle + side.x, turns.y)
			button.root.ZIndex = 4
			Core.icon(button.root, side.icon, 22, C.toneLight, 2)
			button.button.Activated:Connect(function()
				avatar.turn(side.by)
			end)
		end
	end

	local slotTiles: { [string]: Tile.Tile } = {}
	for _, column in { { slots = Browse.left, x = doll.leftX }, { slots = Browse.right, x = doll.rightX } } do
		for i, slot in column.slots do
			local x, y = column.x, doll.top + (i - 1) * doll.step
			local tile = Tile.new(dollFrame, doll.slot, doll.radius)
			tile.root.Position = UDim2.fromOffset(x + doll.slot / 2, y + doll.slot / 2)
			tile.root.ZIndex = 4
			tile.pressed(function()
				local snapshot = controller.get()
				if picked and picked.slot == slot and picked.id == (snapshot.equipped[slot] or snapshot.looks[slot]) then
					picked = nil
				else
					picked = { id = snapshot.equipped[slot] or snapshot.looks[slot], slot = slot }
				end
				dropArmed = nil
				refresh()
			end)
			slotTiles[slot] = tile
			if doll.names then
				local name = label(dollFrame, "Label" .. slot, F.semibold, 13, C.toneLight)
				name.set(Browse.label(slot))
				name.label.Position = UDim2.fromOffset(x - 12, y + doll.slot + 2)
				name.label.Size = UDim2.fromOffset(doll.slot + 24, 18)
			end
		end
	end

	local function slotView(snapshot: any, slot: string): Tile.View
		local worn = snapshot.equipped[slot]
		local look = snapshot.looks[slot]
		local selected = picked ~= nil and picked.slot == slot
		local id = worn or look
		local hotkey = if not phone then HOTBAR_KEYS[slot] else nil
		if id == nil then
			local need = Slots.info[slot].level or 1
			local short = need > playerLevel()
			return {
				kind = "vacant",
				icon = ItemIcons.slot(slot),
				note = if short then `Lv {need}` else hotkey,
				noteBad = short,
				dim = short,
				selected = selected,
			}
		end
		local record = snapshot.items[id]
		local def = Items[record.key]
		local icon, tint = ItemIcons.of(record.key, def)
		return {
			kind = "item",
			icon = icon,
			tint = tint,
			rarity = rarityColour(def),
			pips = pips(def),
			count = if record.count > 1 then tostring(record.count) else nil,
			note = hotkey,
			locked = snapshot.locked[id] == true,
			look = look ~= nil,
			selected = selected,
		}
	end

	local stats = Core.plate(dollFrame, "Stats", { radius = if phone then 9 else 14, glass = 0.4, glow = false, z = 2 })
	at(stats.root, doll.stats)
	local statNames = if doll.level then { "Level", "Health", "Armor" } else { "Health", "Armor" }
	local statTexts = {}
	for i, name in statNames do
		local holder = Core.frame(stats.root, name, 2)
		holder.Position = UDim2.fromScale((i - 1) / #statNames, 0)
		holder.Size = UDim2.fromScale(1 / #statNames, 1)
		local title = label(holder, "Title", F.body, if phone then 10 else 13, C.toneLight)
		title.set(name)
		title.label.Size = UDim2.fromScale(1, 0.45)
		title.label.Position = UDim2.fromScale(0, 0.06)
		local value = label(holder, "Value", F.bold, if phone then 13 else 20, C.text)
		value.label.Size = UDim2.fromScale(1, 0.5)
		value.label.Position = UDim2.fromScale(0, 0.46)
		statTexts[name] = value
	end

	---------------------------------------------------------------- card

	local card = Card.new(root, layout)

	local function close()
		picked = nil
		dropArmed = nil
		refresh()
	end

	-- Which end of the grid the card takes, clear of the tile it is about.
	local function cardSide(id: string): "left" | "right"
		local i = table.find(cellIds, id)
		if i == nil or (i - 1) % grid.cols < grid.cols / 2 then
			return "right"
		end
		return "left"
	end

	local function cardView(snapshot: any): Card.View?
		local chosen = picked
		local id = chosen and chosen.id
		local record = id and snapshot.items[id]
		if chosen == nil or id == nil or record == nil then
			return nil
		end
		local def = Items[record.key]
		local slot = def and def.slot
		local worn = slot ~= nil and (snapshot.equipped[slot] == id or snapshot.looks[slot] == id)
		local locked = snapshot.locked[id] == true
		local name = if def then def.name else record.key
		local kind = if slot then Browse.label(slot) else def and def.kind or "Item"
		if def and def.kind == "Cosmetic" then
			kind ..= " look"
		end

		local rows = {}
		if def then
			local against = if slot and not worn then snapshot.items[snapshot.equipped[slot]] else nil
			for _, row in Browse.compare(def, against and Items[against.key]) do
				local change = ""
				if not worn and row.change ~= 0 then
					change = if row.change > 0 then `▲ {row.change}` else `▼ {-row.change}`
				end
				table.insert(rows, {
					label = row.label,
					value = `+{row.value}`,
					change = change,
					better = row.change > 0,
				})
			end
		end

		local actions: { Card.Action } = {}
		local function action(text: string, style: "primary" | "secondary" | "danger", run: () -> ())
			table.insert(actions, { label = text, kind = style, run = run })
		end
		local function toggleLock()
			ask("lock", { id = id, locked = not locked })
		end

		local note: string? = nil
		if worn then
			assert(slot)
			action("TAKE OFF", "primary", function()
				ask("unequip", { slot = slot, look = snapshot.looks[slot] == id })
			end)
			action(if locked then "UNLOCK" else "LOCK", "secondary", toggleLock)
			if snapshot.equipped[slot] == id and snapshot.looks[slot] then
				action("LOOK OFF", "secondary", function()
					ask("unequip", { slot = slot, look = true })
				end)
			end
		else
			if slot then
				local need = Model.levelNeeded(def, Slots.info[slot])
				if need > playerLevel() then
					note = `Needs level {need}.`
				else
					action(if def.kind == "Cosmetic" then "WEAR" else "EQUIP", "primary", function()
						picked = nil
						ask("equip", { id = id })
						refresh()
					end)
				end
			end
			action(if locked then "UNLOCK" else "LOCK", "secondary", toggleLock)
			if not locked then
				action(if dropArmed == id then "SURE?" else "DROP", "danger", function()
					if dropArmed == id then
						picked = nil
						dropArmed = nil
						ask("discard", { id = id })
					else
						dropArmed = id
					end
					refresh()
				end)
			end
		end

		return {
			name = if record.count > 1 then `{name} x{record.count}` else name,
			meta = if def then `{def.rarity} · {kind}` else kind,
			rarity = rarityColour(def) or C.toneLight,
			rows = rows,
			note = note,
			actions = actions,
			side = if chosen.slot and worn then "right" else cardSide(id),
			close = close,
		}
	end

	---------------------------------------------------------------- painting

	-- The picked item can be dropped, traded or swapped away between patches.
	local function settlePicked(snapshot: any)
		local chosen = picked
		if chosen == nil or chosen.id == nil or table.find(snapshot.bag, chosen.id) then
			return
		end
		local slot = chosen.slot
		if slot == nil then
			picked = nil
		elseif snapshot.equipped[slot] ~= chosen.id and snapshot.looks[slot] ~= chosen.id then
			chosen.id = nil
		end
	end

	function refresh()
		local snapshot = controller.get()
		if snapshot == nil or not root.Visible then
			return
		end
		settlePicked(snapshot)
		local filterSlot = picked and picked.slot
		local query = search.Text
		local shown = Browse.bag(snapshot, Items, query, filterSlot)
		local narrowed = filterSlot ~= nil or string.find(query, "%S") ~= nil

		filter.root.Visible = filterSlot ~= nil
		if filterSlot then
			filter.label.Text = `{Browse.label(filterSlot)}  ×` -- BuilderSans has no ✕
		end

		-- A full view shows the room left; a narrowed one only what matched.
		local count = if narrowed then #shown else math.max(snapshot.capacity, #shown)
		cellIds = shown
		for i = 1, count do
			local tile = cell(i)
			tile.set(if shown[i] then itemView(snapshot, shown[i]) else { kind = "hollow" })
			tile.root.Visible = true
		end
		for i = count + 1, #cells do
			cells[i].root.Visible = false
		end
		local rows = math.ceil(count / grid.cols)
		scroller.CanvasSize = UDim2.fromOffset(0, rows * (grid.cell + grid.gap) - grid.gap + 2 * pad)
		nothing.label.Visible = narrowed and #shown == 0
		nothing.set(
			if query == "" and filterSlot
				then `Nothing in your bag goes in {Browse.label(filterSlot)}.`
				else "Nothing in your bag matches."
		)

		local bagName = if bar.bagName then "Bag " else ""
		local waiting = if snapshot.overflow > 0 then `  +{snapshot.overflow} waiting` else ""
		chipText.set(`{bagName}{#snapshot.bag}/{snapshot.capacity}{waiting}`)

		for slot, tile in slotTiles do
			tile.set(slotView(snapshot, slot))
		end
		if statTexts.Level then
			statTexts.Level.set(tostring(playerLevel()))
		end
		statTexts.Health.set(`+{snapshot.stats.maxHealth}`)
		statTexts.Armor.set(tostring(snapshot.stats.armor))

		card.set(cardView(snapshot))
	end

	search:GetPropertyChangedSignal("Text"):Connect(function()
		local slot = picked and picked.slot
		picked = if slot then { slot = slot } else nil
		dropArmed = nil
		scroller.CanvasPosition = Vector2.zero
		refresh()
	end)
	Players.LocalPlayer:GetAttributeChangedSignal("Level"):Connect(function()
		refresh()
	end)
	controller.onChanged(function()
		refresh()
	end)

	root.Parent = parent

	return {
		root = root,
		setOpen = function(on: boolean)
			if root.Visible == on then
				return
			end
			root.Visible = on
			avatar.setOpen(on)
			-- Every visit starts with the whole bag and nothing picked.
			picked = nil
			dropArmed = nil
			messageTurn += 1
			message.root.Visible = false
			if on then
				refresh()
			else
				search:ReleaseFocus()
				search.Text = ""
			end
		end,
	}
end

function Satchel.bind(inventoryController: any)
	controller = inventoryController
end

-- Builds the page into the menu shell's content area; once.
function Satchel.mount(parent: Frame)
	assert(controller, "Satchel.mount before Satchel.bind")
	local page = mounted
	if page then
		assert(page.root.Parent == parent, "Satchel is already mounted somewhere else")
		return
	end
	mounted = build(parent)
end

-- The menu shell (ScreenController) owns Tab and B and shows this as its Inventory tab.
function Satchel.setOpen(on: boolean)
	local page = mounted
	assert(page, "Satchel.setOpen before Satchel.mount")
	page.setOpen(on)
end

function Satchel.isOpen(): boolean
	return mounted ~= nil and (mounted :: Page).root.Visible
end

return Satchel
