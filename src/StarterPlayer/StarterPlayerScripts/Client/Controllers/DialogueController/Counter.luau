--!strict
--[[
	DialogueController.Counter: a shop counter as a talk with its keeper (the
	approved counter talk, option B, user 2026-12-14). The talk screen's
	camera, bubble and name plate stay; this adds:
	  the list    BUY and SELL tabs (and MAKE where the keeper crafts), the bag
	              and purse chips, and a scroll list
	              of glass rows (picture in its rarity, name, a note, price)
	              where a talk's answers go
	  the pick    the picked row's render stands big on the bubble's left; its
	              name, rarity and kind and a line of facts sit round the
	              keeper's line, which says something about it
	  the button  one, in the bubble's corner: BUY $40 or SELL $30 in gold, or
	              a refusal that says why (REACH LEVEL 20, $150 SHORT, BAG
	              FULL, NOT BOUGHT HERE); a Rare or better sale asks once more
	              in ember (YES, SELL)
	  making      a recipe's row says what's still missing; its facts show each
	              material's picture and have / need, and the fee; MAKE $225
	              hands over the materials and fee for the item at once
	  the card    YOU BOUGHT after a purchase, YOU MADE after a craft (Bought)
	The server decides every trade; refusals come back in the keeper's words.

	  Counter.new(groups, layout, hooks) -> Counter
	  c.sayPlace                 where the keeper's line sits in the bubble (Bubble.setSay)
	  c.open(data, at)           a Shop screen's data, shown from os.clock() `at`
	  c.update(data)             fresh data after a trade
	  c.close()
	  c.move(step)               the arrows: the next or last row
	  c.press()                  the advance key once the line is out: the button
	  c.tab(index)               1 BUY, 2 SELL, 3 MAKE (the number keys)
	  c.back() -> boolean        gamepad B: closes the card if it's up
	  c.refreshBag()             the bag changed
	  c.step(now, alpha)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local VendorTable = require(ReplicatedStorage.Shared.Tables.Vendors)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local ItemArt = require(UiFolder.ItemArt)
local Tokens = require(UiFolder.Tokens)
local Bought = require(script.Parent.Bought)
local Bubble = require(script.Parent.Bubble)
local Buttons = require(UiFolder.Glass.Buttons)
local Fade = require(script.Parent.Fade)
local Layout = require(script.Parent.Layout)
local Screen = require(script.Parent.Screen)

local C = Core.C
local F = Core.F
local ART = Core.Art.plate

export type Tab = "buy" | "sell" | "make"
export type Hooks = {
	say: (line: string) -> (), -- the keeper's line, typed into the bubble
	request: (intent: string, payload: { [string]: any }, done: (ok: boolean, err: string?) -> ()) -> (),
	equip: (item: string, done: (ok: boolean, err: string?) -> ()) -> (),
	bag: () -> (number?, number?), -- records in the bag, and room; nil until the inventory loads
}
export type Counter = {
	sayPlace: Bubble.SayPlace,
	open: (data: any, at: number) -> (),
	update: (data: any) -> (),
	close: () -> (),
	move: (step: number) -> (),
	press: () -> (),
	tab: (index: number) -> (),
	back: () -> boolean,
	refreshBag: () -> (),
	step: (now: number, alpha: number) -> (),
}

type Box = Layout.Box
type Look = {
	list: Box, -- the tabs' row and the scroll list under it
	head: number,
	tab: Vector2,
	chip: number,
	chipIcon: number,
	rowHeight: number,
	rowGap: number,
	thumb: number,
	rowName: number,
	rowNote: number,
	rowPrice: number,
	tabWords: number,
	chipWords: number,
	name: { x: number, y: number, h: number }, -- the picked item's name over the line
	nameSize: number,
	tag: number,
	say: Bubble.SayPlace,
	facts: { x: number, y: number, h: number },
	factWords: number,
	factGap: number,
	art: Box,
	button: Box,
	buttonWords: number,
}

local box = function(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

-- The canvas's numbers (tools/vfx/out/shop-mock/screen_talkshop.py), its rows taller (user, 2026-12-14).
local LOOKS: { pc: Look, phone: Look } = {
	pc = {
		list = box(1296, 96, 560, 700),
		head = 50,
		tab = Vector2.new(84, 50),
		chip = 37,
		chipIcon = 20,
		rowHeight = 92,
		rowGap = 10,
		thumb = 70,
		rowName = Layout.words(20),
		rowNote = Layout.words(14),
		rowPrice = Layout.words(20),
		tabWords = Layout.heading(15),
		chipWords = Layout.words(16),
		name = { x = 680, y = 860, h = 32 },
		nameSize = Layout.heading(24),
		tag = Layout.words(13),
		say = { left = 300, top = 88, right = 320, size = Layout.words(23), pitch = 32 },
		facts = { x = 680, y = 986, h = 22 },
		factWords = Layout.words(15),
		factGap = 24,
		art = box(396, 852, 260, 178),
		button = box(1236, 952, 280, 62),
		buttonWords = Layout.heading(18),
	},
	phone = {
		list = box(489, 52, 308, 202),
		head = 40,
		tab = Vector2.new(58, 40),
		chip = 28,
		chipIcon = 14,
		rowHeight = 52,
		rowGap = 6,
		thumb = 40,
		rowName = Layout.words(13),
		rowNote = Layout.words(10),
		rowPrice = Layout.words(13),
		tabWords = Layout.heading(12),
		chipWords = Layout.words(11),
		name = { x = 214, y = 276, h = 20 },
		nameSize = Layout.heading(14),
		tag = Layout.words(9),
		say = { left = 150, top = 40, right = 190, size = Layout.words(13), pitch = 18 },
		facts = { x = 214, y = 352, h = 16 },
		factWords = Layout.words(11),
		factGap = 14,
		art = box(70, 282, 140, 96),
		button = box(600, 326, 168, 44),
		buttonWords = Layout.heading(12),
	},
}

local ASK_FROM = { Rare = true, Epic = true, Legendary = true } -- sales asked twice
local COMPACT_FROM = 3 -- materials in a recipe from which its facts drop the names, to fit
local INTENTS: { [Tab]: string } = { buy = "Shop.Buy", sell = "Shop.Sell", make = "Shop.Craft" }
local TAB_KEYS: { Tab } = { "buy", "sell", "make" }
local LEVEL = "Level" -- the player's attribute (Experience)
local ROW_RADIUS = 14
local ROW_EDGE = 4
local THUMB_RADIUS = 10
local THUMB_POOL = 0.78
local CHIP_RADIUS = 10
local CHIP_GLASS = 0.62
local CHIP_RIM = 0.32
local TAB_RADIUS = 12
local TAB_GAP = 6
local BUTTON_RADIUS = 14
local BAR = 4 -- the scroll bar, and the room kept for it
local TAB_TRACKING = Layout.headingTracking(0.16, "capitals")
local TAG_TRACKING = Layout.wordsTracking(0.16)
local NAME_TRACKING = Layout.headingTracking(0.03, "smallCaps")
local BUTTON_TRACKING = Layout.headingTracking(0.14, "capitals")
local DULL = Color3.fromRGB(150, 152, 156) -- a picture that can't be had here
local DULL_A = 0.4
local GREY = Color3.fromHex("a9adb4")
local FAINT = Color3.fromHex("8b9097")
local BAD = Color3.fromHex("ff8c7a")
local GOOD = C.good
local ART_SHADOW = 0.45
local TAB_GOLD = Core.stops({ { 0, "fff0c4" }, { 0.45, "f2d07c" }, { 1, "c99a45" } })
local PICKED = Core.lookFrom("idle", { rim = C.goldRim, rimA = 1, glow = C.gold, glowA = 0.32 })

local LINES = {
	empty = "Your bag's empty, friend. Bring me something worth buying.",
	level = "The %s? That's for seasoned hands. Come back at level %d.",
	short = "That's %s, friend. You're %s short.",
	bagFull = "Your bag's full, friend. Make some room first.",
	pitch = "The %s. %s, and it's yours.",
	offer = "I'll give you %s for that %s.",
	offerMany = "I'll give you %s for the %d of them.",
	ask = "A %s piece, that. Once it's sold, it's gone. Still want %s?",
	notHere = "I don't trade in %s. %s does.",
	notAnywhere = "I don't trade in %s, and nobody in town does.",
	bought = "Pleasure doing business.",
	made = "There. Finest work in the territory, if I say so myself.",
	ready = "You've got the makings. %s for the work and it's yours.",
	makingsOne = "You're short on %s, %d more to go.",
	makingsMany = "You're short on the makings: %s.",
	fee = "That's %s for the work, friend. You're %s short.",
	sold = "There you go, %s.",
}
-- The server's refusals (Vendors), in the keeper's words.
local REFUSALS: { [string]: string } = {
	["not at the counter"] = "You've stepped away from the counter.",
	["not sold here"] = "I don't sell that here.",
	level = "That's for seasoned hands. Come back when you've more levels.",
	["not enough"] = "You're short on dollars for that one.",
	["bag full"] = LINES.bagFull,
	["not in bag"] = "That isn't in your bag any more.",
	["not bought here"] = "I don't trade in that.",
	["nothing to sell"] = "There's nothing there I'd buy.",
	["purse full"] = "Your purse can't hold that much more.",
	["not loaded"] = "Hold on, your things are still coming in.",
	["not made here"] = "I don't make that here.",
	materials = "You're short on the makings for that one.",
	closed = "Counter's shut for now.",
	timeout = "Sorry, didn't catch that. Say again?",
}
local LABELS = {
	buy = "BUY",
	sell = "SELL",
	make = "MAKE",
	craft = "MAKE  %s",
	makings = "NEED MATERIALS",
	level = "REACH LEVEL %d",
	short = "%s SHORT",
	bagFull = "BAG FULL",
	notHere = "NOT BOUGHT HERE",
	nothing = "NOTHING TO SELL",
	pay = "BUY  %s",
	take = "SELL  %s",
	ask = "YES, SELL  %s",
}

type Row = {
	id: string, -- the item key (buy) or serial (sell)
	item: string,
	name: string,
	price: number, -- one (buy), the whole record (sell) or the fee (make)
	count: number,
	level: number,
	owned: number,
	serial: string?,
	needs: { Need }?, -- a recipe's materials (make)
}
type Need = { item: string, name: string, count: number, have: number }

type Built = { root: GuiObject, setPicked: (on: boolean) -> () }

local Counter = {}

local function money(n: number): string
	local digits = tostring(math.floor(n))
	local grouped = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(grouped, 1, 1) == "," then
		grouped = string.sub(grouped, 2)
	end
	return `${grouped}`
end

local function capital(text: string): string
	return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

local function rarityOf(key: string): Color3
	local item = Items[key]
	return Tokens.colour[if item then item.rarity else "Common"] :: Color3
end

local function kindOf(key: string): string
	local item = Items[key]
	if item == nil then
		return ""
	end
	return if item.slot == "Bag" then "Bag" else item.kind
end

local function levelNow(): number
	local level = Players.LocalPlayer:GetAttribute(LEVEL)
	return if type(level) == "number" then level else 1
end

-- Where else in town buys `key`, for the keeper to point at.
local function buyerOf(key: string, except: string): string?
	for id, vendor in VendorTable do
		if id ~= except and vendor.buys and vendor.buys[key] then
			return vendor.called
		end
	end
	return nil
end

-- The materials a recipe still lacks, in its order.
local function shortOf(row: Row): { Need }
	local short = {}
	for _, need in row.needs or {} do
		if need.have < need.count then
			table.insert(short, need)
		end
	end
	return short
end

-- The counter's own pitch for an item on its `sells` or `crafts` list.
local function pitchOf(shop: string, list: "sells" | "crafts", item: string): string?
	local vendor = VendorTable[shop]
	for _, row in if vendor then (vendor :: any)[list] or {} else {} do
		if row.item == item then
			return row.pitch
		end
	end
	return nil
end

local function rowsOf(data: any, tab: Tab): { Row }
	local rows: { Row } = {}
	local list = data[tab]
	for _, entry in if type(list) == "table" then list else {} do
		if type(entry) ~= "table" or Items[entry.item] == nil then
			continue
		end
		if tab == "make" then
			table.insert(rows, {
				id = entry.item,
				item = entry.item,
				name = entry.name,
				price = entry.fee,
				count = 1,
				level = entry.level or 1,
				owned = entry.owned or 0,
				needs = entry.needs,
			})
		elseif tab == "buy" then
			table.insert(rows, {
				id = entry.item,
				item = entry.item,
				name = entry.name,
				price = entry.price,
				count = 1,
				level = entry.level or 1,
				owned = entry.owned or 0,
			})
		else
			table.insert(rows, {
				id = entry.serial,
				item = entry.item,
				name = entry.name,
				price = entry.value,
				count = entry.count,
				level = 1,
				owned = 0,
				serial = entry.serial,
			})
		end
	end
	return rows
end

local function sized(parent: Instance, name: string, options: Core.TextOptions, height: number): Core.Text
	local t = Core.text(parent, name, options)
	t.label.Size = UDim2.new(1, 0, 0, height)
	return t
end

-- Where a counter's line sits in the bubble on this layout (the ticket window's too).
function Counter.sayPlaceFor(layout: Layout.Layout): Bubble.SayPlace
	return if layout.name == "phone" then LOOKS.phone.say else LOOKS.pc.say
end

function Counter.new(groups: Screen.Groups, layout: Layout.Layout, hooks: Hooks): Counter
	local phone = layout.name == "phone"
	local look = if phone then LOOKS.phone else LOOKS.pc
	local list = look.list

	-- Everything but the card fades in and out together.
	local side = Core.frame(groups.bottomRight, "Counter", 6)
	side.Size = UDim2.fromScale(1, 1)
	local low = Core.frame(groups.bottom, "Counter", 6)
	low.Size = UDim2.fromScale(1, 1)
	local sideFade = Fade.new(side)
	local lowFade = Fade.new(low)

	-- Tabs and chips -------------------------------------------------------------

	local head = Core.frame(side, "Head", 2)
	Core.place(head, list.x, list.y, list.w, look.head)
	type TabButton = { button: TextButton, fill: ImageLabel, rim: ImageLabel, words: TextLabel }
	local tabs: { [Tab]: TabButton } = {}
	local chooseTab: (tab: Tab) -> ()
	for i, tab: Tab in { "buy", "sell", "make" } :: { Tab } do
		local b = Instance.new("TextButton")
		b.Name = tab
		b.Text = ""
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.ZIndex = 2
		Core.place(b, (i - 1) * (look.tab.X + TAB_GAP), 0, look.tab.X, look.tab.Y)
		b.Parent = head
		local fill = Core.slice(b, ART, "fill", TAB_RADIUS, C.white, 0, 2)
		local rim = Core.slice(b, ART, "rim", TAB_RADIUS, C.silver, 1, 3)
		local words = Core.text(b, "Words", { font = F.heading, size = look.tabWords, colour = C.silverHi, tracking = TAB_TRACKING, z = 4 })
		words.label.Size = UDim2.fromScale(1, 1)
		words.set(LABELS[tab])
		tabs[tab] = { button = b, fill = fill, rim = rim, words = words.label }
		Core.pressable(b, 1.04, 0.96)
		b.Activated:Connect(function()
			chooseTab(tab)
		end)
	end
	local tabGradient = Core.gradient(tabs.buy.fill, TAB_GOLD, nil, 90)
	local function paintTabs(on: Tab)
		for tab, t in tabs do
			local picked = tab == on
			t.fill.ImageColor3 = if picked then C.white else C.glass
			t.fill.ImageTransparency = if picked then 0 else 0.45
			t.rim.ImageColor3 = if picked then C.goldRim else C.silver
			t.rim.ImageTransparency = Core.rimTransparency(if picked then 1 else 0.4, TAB_RADIUS / ART.big, 1)
			t.words.TextColor3 = if picked then Buttons.INK else C.silverHi
			if picked then
				tabGradient.Parent = t.fill
			end
		end
	end

	local chips = Core.frame(head, "Chips", 2)
	chips.Size = UDim2.fromScale(1, 1)
	local chipList = Instance.new("UIListLayout")
	chipList.FillDirection = Enum.FillDirection.Horizontal
	chipList.HorizontalAlignment = Enum.HorizontalAlignment.Right
	chipList.VerticalAlignment = Enum.VerticalAlignment.Center
	chipList.SortOrder = Enum.SortOrder.LayoutOrder
	chipList.Padding = UDim.new(0, 8)
	chipList.Parent = chips
	local function chip(name: string, icon: string, colour: Color3, order: number): TextLabel
		local c = Core.frame(chips, name, 2)
		c.AutomaticSize = Enum.AutomaticSize.X
		c.Size = UDim2.fromOffset(0, look.chip)
		c.LayoutOrder = order
		Core.slice(c, ART, "fill", CHIP_RADIUS, C.glass, 1 - CHIP_GLASS, 1)
		Core.slice(c, ART, "rim", CHIP_RADIUS, C.silver, Core.rimTransparency(CHIP_RIM, CHIP_RADIUS / ART.big, 1), 1)
		local inside = Core.frame(c, "Inside", 2)
		inside.AutomaticSize = Enum.AutomaticSize.X
		inside.Size = UDim2.fromScale(0, 1)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, math.round(look.chipWords * 0.7))
		pad.PaddingRight = UDim.new(0, math.round(look.chipWords * 0.7))
		pad.Parent = inside
		local row = Instance.new("UIListLayout")
		row.FillDirection = Enum.FillDirection.Horizontal
		row.VerticalAlignment = Enum.VerticalAlignment.Center
		row.SortOrder = Enum.SortOrder.LayoutOrder
		row.Padding = UDim.new(0, 6)
		row.Parent = inside
		local i = Core.icon(inside, icon, look.chipIcon, colour, 3)
		i.AnchorPoint = Vector2.zero
		i.LayoutOrder = 1
		local words = Core.text(inside, "Words", { font = F.bold, size = look.chipWords, colour = C.text, z = 3 })
		words.label.AutomaticSize = Enum.AutomaticSize.X
		words.label.Size = UDim2.fromScale(0, 1)
		words.label.LayoutOrder = 2
		return words.label
	end
	local bagWords = chip("Bag", "inventory", C.silverHi, 1)
	local bagChip = chips:FindFirstChild("Bag") :: Frame
	local purseWords = chip("Purse", "coin", C.gold, 2)
	purseWords.TextColor3 = C.goldHi

	-- The scroll list ----------------------------------------------------------------

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "List"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.CanvasSize = UDim2.new()
	scroller.ScrollBarThickness = BAR
	scroller.ScrollBarImageColor3 = C.gold
	scroller.VerticalScrollBarInset = Enum.ScrollBarInset.None
	scroller.Selectable = false
	scroller.ZIndex = 2
	local listTop = list.y + look.head + 8
	Core.place(scroller, list.x, listTop, list.w, list.y + list.h - listTop)
	scroller.Parent = side
	local rowList = Instance.new("UIListLayout")
	rowList.SortOrder = Enum.SortOrder.LayoutOrder
	rowList.Padding = UDim.new(0, look.rowGap)
	rowList.Parent = scroller
	-- Room round the rows for their glow, inside the clip.
	local rowPad = Instance.new("UIPadding")
	rowPad.PaddingTop = UDim.new(0, 2)
	rowPad.PaddingBottom = UDim.new(0, 2)
	rowPad.PaddingLeft = UDim.new(0, 2)
	rowPad.Parent = scroller

	-- The picked item, round the bubble -------------------------------------------------

	local artBox = Core.frame(low, "Art", 3)
	Core.place(artBox, look.art.x, look.art.y, look.art.w, look.art.h)
	local shadow = Core.image(artBox, "Shadow", 3)
	shadow.Size = UDim2.fromScale(1, 1)
	shadow.Position = UDim2.fromOffset(0, if phone then 5 else 10)
	shadow.ScaleType = Enum.ScaleType.Fit
	shadow.ImageColor3 = C.night
	shadow.ImageTransparency = ART_SHADOW
	local picture = Core.image(artBox, "Picture", 4)
	picture.Size = UDim2.fromScale(1, 1)
	picture.ScaleType = Enum.ScaleType.Fit

	local nameRow = Core.frame(low, "Name", 3)
	Core.place(nameRow, look.name.x, look.name.y, 800, look.name.h)
	local nameList = Instance.new("UIListLayout")
	nameList.FillDirection = Enum.FillDirection.Horizontal
	nameList.VerticalAlignment = Enum.VerticalAlignment.Bottom
	nameList.SortOrder = Enum.SortOrder.LayoutOrder
	nameList.Padding = UDim.new(0, math.round(look.nameSize * 0.6))
	nameList.Parent = nameRow
	local itemName = Core.text(nameRow, "Item", {
		font = F.heading,
		size = look.nameSize,
		colour = C.silverHi,
		tracking = NAME_TRACKING,
		caps = true,
		alignY = Enum.TextYAlignment.Bottom,
		shadow = 0.6,
		z = 3,
	})
	itemName.label.AutomaticSize = Enum.AutomaticSize.X
	itemName.label.Size = UDim2.fromScale(0, 1)
	itemName.label.LayoutOrder = 1
	local itemTag = Core.text(nameRow, "Tag", {
		font = F.bold,
		size = look.tag,
		colour = C.text,
		tracking = TAG_TRACKING,
		alignY = Enum.TextYAlignment.Bottom,
		z = 3,
	})
	itemTag.label.AutomaticSize = Enum.AutomaticSize.X
	itemTag.label.Size = UDim2.new(0, 0, 1, -math.round(look.nameSize * 0.12))
	itemTag.label.LayoutOrder = 2

	local facts = Core.frame(low, "Facts", 3)
	Core.place(facts, look.facts.x, look.facts.y, look.button.x - look.facts.x - 16, look.facts.h)
	local factList = Instance.new("UIListLayout")
	factList.FillDirection = Enum.FillDirection.Horizontal
	factList.VerticalAlignment = Enum.VerticalAlignment.Center
	factList.SortOrder = Enum.SortOrder.LayoutOrder
	factList.Padding = UDim.new(0, look.factGap)
	factList.Parent = facts

	local action = Instance.new("TextButton")
	action.Name = "Action"
	action.Text = ""
	action.AutoButtonColor = false
	action.BackgroundTransparency = 1
	action.ZIndex = 4
	Core.place(action, look.button.x, look.button.y, look.button.w, look.button.h)
	action.Parent = low
	local actionWords = Core.text(action, "Words", { font = F.heading, size = look.buttonWords, colour = C.silverHi, tracking = BUTTON_TRACKING, z = 5 })
	actionWords.label.Size = UDim2.fromScale(1, 1)
	local face = Buttons.face(action, actionWords.label, BUTTON_RADIUS)
	local actionKind: Buttons.Kind = "off"
	Core.pressable(action, 1.04, 0.96, function(on)
		face.paint(on and actionKind ~= "off")
	end)

	-- State ----------------------------------------------------------------------------

	local data: any = nil
	local shop = ""
	local tab: Tab = "buy"
	local rows: { Row } = {}
	local built: { Built } = {}
	local picks: { [Tab]: string? } = {}
	local armed: string? = nil -- a sale's serial waiting for its YES
	local busy = false
	local openAt: number? = nil
	local closing = false
	local bought: Bought.Bought

	local function current(): Row?
		local id = picks[tab]
		for _, row in rows do
			if row.id == id then
				return row
			end
		end
		return nil
	end

	local bagRoom = hooks.bag

	-- Whether this keeper makes anything (the MAKE tab shows only then).
	local function crafts(): boolean
		return data ~= nil and type(data.make) == "table" and #data.make > 0
	end

	local function paintChips()
		local used, room = bagRoom()
		bagWords.Text = if used and room then `{used} / {room}` else "-"
		bagWords.TextColor3 = if used and room and used >= room then BAD else C.text
		purseWords.Text = money(if data then data.dollars or 0 else 0)
	end

	-- What the button says and does for the picked row, and the keeper's line about it.
	type Verdict = { kind: Buttons.Kind, label: string, line: string, go: (() -> ())? }
	local trade: (row: Row) -> ()
	local function verdict(row: Row?): Verdict
		if row == nil then
			return { kind = "off", label = if tab == "sell" then LABELS.nothing else "", line = LINES.empty }
		end
		local item = Items[row.item]
		if tab == "make" then
			local missing = shortOf(row)
			local feeShort = row.price - (if data then data.dollars or 0 else 0)
			local used, room = bagRoom()
			if levelNow() < row.level then
				return {
					kind = "off",
					label = string.format(LABELS.level, row.level),
					line = string.format(LINES.level, row.name, row.level),
				}
			elseif #missing == 1 then
				return {
					kind = "off",
					label = LABELS.makings,
					line = string.format(LINES.makingsOne, missing[1].name, missing[1].count - missing[1].have),
				}
			elseif #missing > 1 then
				local names = {}
				for _, need in missing do
					table.insert(names, `{need.count - need.have} {need.name}`)
				end
				return { kind = "off", label = LABELS.makings, line = string.format(LINES.makingsMany, table.concat(names, ", ")) }
			elseif feeShort > 0 then
				return {
					kind = "off",
					label = string.format(LABELS.short, money(feeShort)),
					line = string.format(LINES.fee, money(row.price), money(feeShort)),
				}
			elseif used and room and used >= room and (item.stack or 1) <= 1 then
				return { kind = "off", label = LABELS.bagFull, line = LINES.bagFull }
			end
			return {
				kind = "gold",
				label = string.format(LABELS.craft, money(row.price)),
				line = pitchOf(shop, "crafts", row.item) or string.format(LINES.ready, money(row.price)),
				go = function()
					trade(row)
				end,
			}
		end
		if tab == "buy" then
			local short = row.price - (if data then data.dollars or 0 else 0)
			local used, room = bagRoom()
			local stacks = (item.stack or 1) > 1
			if levelNow() < row.level then
				return {
					kind = "off",
					label = string.format(LABELS.level, row.level),
					line = string.format(LINES.level, row.name, row.level),
				}
			elseif short > 0 then
				return {
					kind = "off",
					label = string.format(LABELS.short, money(short)),
					line = string.format(LINES.short, money(row.price), money(short)),
				}
			elseif used and room and used >= room and not stacks then
				return { kind = "off", label = LABELS.bagFull, line = LINES.bagFull }
			end
			local pitch = pitchOf(shop, "sells", row.item)
			return {
				kind = "gold",
				label = string.format(LABELS.pay, money(row.price)),
				line = pitch or string.format(LINES.pitch, row.name, money(row.price)),
				go = function()
					trade(row)
				end,
			}
		end
		if row.price <= 0 then
			local buyer = buyerOf(row.item, shop)
			local lower = string.lower(row.name)
			return {
				kind = "off",
				label = LABELS.notHere,
				line = if buyer then string.format(LINES.notHere, lower, capital(buyer)) else string.format(LINES.notAnywhere, lower),
			}
		end
		if armed == row.id then
			return {
				kind = "warn",
				label = string.format(LABELS.ask, money(row.price)),
				line = string.format(LINES.ask, string.lower(item.rarity), money(row.price)),
				go = function()
					trade(row)
				end,
			}
		end
		return {
			kind = "gold",
			label = string.format(LABELS.take, money(row.price)),
			line = if row.count > 1
				then string.format(LINES.offerMany, money(row.price), row.count)
				else string.format(LINES.offer, money(row.price), row.name),
			go = function()
				if ASK_FROM[item.rarity] and armed ~= row.id then
					armed = row.id
					local ask = verdict(row)
					lowFade.restyle(function()
						actionKind = ask.kind
						face.set(ask.kind)
						actionWords.set(ask.label)
					end)
					hooks.say(ask.line)
				else
					trade(row)
				end
			end,
		}
	end

	local function fact(name: string, value: string, tone: Color3?, order: number)
		local f = Core.frame(facts, name, 3)
		f.AutomaticSize = Enum.AutomaticSize.X
		f.Size = UDim2.fromScale(0, 1)
		f.LayoutOrder = order
		local l = Instance.new("UIListLayout")
		l.FillDirection = Enum.FillDirection.Horizontal
		l.VerticalAlignment = Enum.VerticalAlignment.Center
		l.SortOrder = Enum.SortOrder.LayoutOrder
		l.Padding = UDim.new(0, math.round(look.factWords * 0.5))
		l.Parent = f
		for i, part in { { value = name, font = F.body, colour = C.toneLight }, { value = value, font = F.bold, colour = tone or C.text } } do
			local t = Core.text(f, `Part{i}`, { font = part.font, size = look.factWords, colour = part.colour, shadow = 0.6, z = 3 })
			t.label.AutomaticSize = Enum.AutomaticSize.X
			t.label.Size = UDim2.fromScale(0, 1)
			t.label.LayoutOrder = i
			t.set(part.value)
		end
	end

	-- A material's picture, its name (unless `compact`) and have / need, green once there's enough.
	local function materialFact(need: Need, order: number, compact: boolean)
		local f = Core.frame(facts, need.item, 3)
		f.AutomaticSize = Enum.AutomaticSize.X
		f.Size = UDim2.fromScale(0, 1)
		f.LayoutOrder = order
		local l = Instance.new("UIListLayout")
		l.FillDirection = Enum.FillDirection.Horizontal
		l.VerticalAlignment = Enum.VerticalAlignment.Center
		l.SortOrder = Enum.SortOrder.LayoutOrder
		l.Padding = UDim.new(0, math.round(look.factWords * 0.4))
		l.Parent = f
		local picture = Core.image(f, "Picture", 3)
		picture.Size = UDim2.fromOffset(look.facts.h, look.facts.h)
		picture.ScaleType = Enum.ScaleType.Fit
		picture.Image = ItemArt.of(need.item) or ""
		picture.LayoutOrder = 1
		local parts = {}
		if not compact then
			table.insert(parts, { value = need.name, font = F.body, colour = C.toneLight })
		end
		table.insert(parts, { value = `{need.have}/{need.count}`, font = F.bold, colour = if need.have >= need.count then GOOD else BAD })
		for i, part in parts do
			local t = Core.text(f, `Part{i}`, { font = part.font, size = look.factWords, colour = part.colour, shadow = 0.6, z = 3 })
			t.label.AutomaticSize = Enum.AutomaticSize.X
			t.label.Size = UDim2.fromScale(0, 1)
			t.label.LayoutOrder = i + 1
			t.set(part.value)
		end
	end

	-- The picked row's pieces round the bubble, its button and (if `speak`) the keeper's line.
	local function showPick(speak: boolean)
		local row = current()
		local v = verdict(row)
		lowFade.restyle(function()
			for _, child in facts:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			artBox.Visible = row ~= nil
			nameRow.Visible = row ~= nil
			if row then
				local item = Items[row.item]
				local rarity = rarityOf(row.item)
				local art = ItemArt.of(row.item) or ""
				picture.Image = art
				shadow.Image = art
				itemName.set(row.name)
				itemTag.label.TextColor3 = rarity
				itemTag.set(string.upper(`{item.rarity} {kindOf(row.item)}`))
				if tab == "make" then
					local needs = row.needs or {}
					for i, need in needs do
						materialFact(need, i, #needs >= COMPACT_FROM)
					end
					fact("Fee", money(row.price), if row.price > (data.dollars or 0) then BAD else nil, #needs + 1)
				elseif tab == "buy" then
					if item.space then
						fact("Bag space", `+{item.space}`, GOOD, 1)
					elseif item.about then
						fact("Use", item.about, nil, 1)
					end
					fact("Needs level", tostring(row.level), if levelNow() < row.level then BAD else nil, 2)
					fact("You own", tostring(row.owned), nil, 3)
				else
					fact("You carry", tostring(row.count), nil, 1)
					fact("Pays", if row.price > 0 then money(row.price) else "Not here", if row.price > 0 then GOOD else nil, 2)
				end
			end
			actionKind = v.kind
			face.set(v.kind)
			action.Visible = v.label ~= ""
			actionWords.set(v.label)
		end)
		if speak then
			hooks.say(v.line)
		end
	end

	local function paintRows()
		local id = picks[tab]
		sideFade.restyle(function()
			for i, b in built do
				b.setPicked(rows[i].id == id)
			end
		end)
	end

	local function pick(id: string)
		if picks[tab] == id then
			return
		end
		picks[tab] = id
		armed = nil
		paintRows()
		showPick(true)
	end

	-- One row of the list.
	local function buildRow(row: Row, order: number): Built
		local plate = Core.plate(scroller, row.id, { radius = ROW_RADIUS, edge = ROW_EDGE, button = true, z = 2 })
		local root = plate.root :: TextButton
		root.Size = UDim2.fromOffset(list.w - BAR - 8, look.rowHeight)
		root.LayoutOrder = order
		root.Selectable = false
		local item = Items[row.item]
		local level = levelNow()
		local locked = tab ~= "sell" and level < row.level
		local cant = locked or (tab == "sell" and row.price <= 0)
		local short = tab ~= "sell" and not locked and row.price > (data.dollars or 0)
		local missing = if tab == "make" then shortOf(row) else {}

		local margin = math.round((look.rowHeight - look.thumb) / 2)
		local thumb = Core.frame(root, "Thumb", 2)
		Core.place(thumb, margin, margin, look.thumb, look.thumb)
		Core.slice(thumb, ART, "fill", THUMB_RADIUS, rarityOf(row.item), THUMB_POOL, 2)
		local art = Core.image(thumb, "Art", 3)
		art.AnchorPoint = Vector2.new(0.5, 0.5)
		art.Position = UDim2.fromScale(0.5, 0.5)
		art.Size = UDim2.fromScale(0.88, 0.88)
		art.ScaleType = Enum.ScaleType.Fit
		art.Image = ItemArt.of(row.item) or ""
		if cant then
			art.ImageColor3 = DULL
			art.ImageTransparency = DULL_A
		end

		local left = margin * 2 + look.thumb
		local price = Core.text(root, "Price", {
			font = if tab == "sell" and row.price <= 0 then F.semibold else F.bold,
			size = look.rowPrice,
			colour = if locked or cant then FAINT elseif short then BAD else C.goldHi,
			alignX = Enum.TextXAlignment.Right,
			z = 3,
		})
		price.label.AnchorPoint = Vector2.new(1, 0)
		price.label.Position = UDim2.new(1, -margin, 0, 0)
		price.label.AutomaticSize = Enum.AutomaticSize.X
		price.label.Size = UDim2.fromScale(0, 1)
		price.set(if tab == "sell" and row.price <= 0 then "Not here" else money(row.price))

		local words = Core.frame(root, "Words", 3)
		words.Position = UDim2.fromOffset(left, 0)
		words.Size = UDim2.new(1, -left - look.rowPrice * 5, 1, 0)
		local stack = Instance.new("UIListLayout")
		stack.SortOrder = Enum.SortOrder.LayoutOrder
		stack.VerticalAlignment = Enum.VerticalAlignment.Center
		stack.Padding = UDim.new(0, math.round(look.rowNote * 0.35))
		stack.Parent = words
		local name = sized(words, "Name", {
			font = F.semibold,
			size = look.rowName,
			colour = if cant then GREY else C.text,
			alignX = Enum.TextXAlignment.Left,
			z = 3,
		}, Layout.lineBox(look.rowName, Layout.EM.words, 1.1))
		name.label.TextTruncate = Enum.TextTruncate.AtEnd
		name.label.LayoutOrder = 1
		name.set(row.name)
		local noteRow = Core.frame(words, "Note", 3)
		noteRow.Size = UDim2.new(1, 0, 0, Layout.lineBox(look.rowNote, Layout.EM.words))
		noteRow.LayoutOrder = 2
		local noteList = Instance.new("UIListLayout")
		noteList.FillDirection = Enum.FillDirection.Horizontal
		noteList.VerticalAlignment = Enum.VerticalAlignment.Center
		noteList.SortOrder = Enum.SortOrder.LayoutOrder
		noteList.Padding = UDim.new(0, 4)
		noteList.Parent = noteRow
		if locked then
			local lock = Core.icon(noteRow, "lock", look.rowNote, BAD, 3)
			lock.AnchorPoint = Vector2.zero
			lock.LayoutOrder = 1
		end
		local noteText = if locked then `Level {row.level}`
			elseif #missing > 0 then `{missing[1].have}/{missing[1].count} {missing[1].name}`
			elseif tab == "make" then "Ready to make"
			elseif tab == "buy" and row.owned > 0 then `Own {row.owned}`
			elseif tab == "sell" and row.count > 1 then `x{row.count}`
			else kindOf(row.item)
		local noteColour = if locked or #missing > 0 then BAD elseif tab == "make" then GOOD else C.toneLight
		local note = Core.text(noteRow, "Words", { font = F.body, size = look.rowNote, colour = noteColour, z = 3 })
		note.label.AutomaticSize = Enum.AutomaticSize.X
		note.label.Size = UDim2.fromScale(0, 1)
		note.label.LayoutOrder = 2
		note.set(noteText)
		if item == nil then
			warn(`[Counter] no item '{row.item}'`)
		end

		local picked = false
		local hovered = false
		local function paint()
			plate.setLook(if picked then PICKED elseif hovered then Layout.LOOKS.hover else "idle")
			name.label.TextColor3 = if cant then GREY elseif picked then C.goldHi else C.text
		end
		Core.pressable(root, 1.02, 0.98, function(on)
			hovered = on
			sideFade.restyle(paint)
		end)
		root.Activated:Connect(function()
			pick(row.id)
		end)
		paint()
		return {
			root = root,
			setPicked = function(on: boolean)
				picked = on
				paint()
			end,
		}
	end

	local function rebuild()
		rows = rowsOf(data, tab)
		-- A pick that's gone (sold) moves to the row in its place.
		local id = picks[tab]
		local keep = false
		for _, row in rows do
			keep = keep or row.id == id
		end
		if not keep then
			picks[tab] = if rows[1] then rows[1].id else nil
		end
		sideFade.restyle(function()
			for _, b in built do
				b.root:Destroy()
			end
			table.clear(built)
			for i, row in rows do
				built[i] = buildRow(row, i)
			end
			tabs.make.button.Visible = crafts()
			-- A phone's list is too narrow for three tabs and both chips; BAG FULL still shows on the button.
			bagChip.Visible = not (phone and crafts())
			paintTabs(tab)
		end)
		paintRows()
		paintChips()
	end

	-- Keeps the picked row inside the scroller's view.
	local function reveal()
		local index = nil
		for i, row in rows do
			if row.id == picks[tab] then
				index = i
			end
		end
		if index == nil then
			return
		end
		local step = look.rowHeight + look.rowGap
		local top = (index - 1) * step
		local view = scroller.AbsoluteWindowSize.Y / math.max(scroller.AbsoluteSize.Y, 1) * scroller.Size.Y.Offset
		local at = scroller.CanvasPosition.Y
		if top < at then
			scroller.CanvasPosition = Vector2.new(0, top)
		elseif top + look.rowHeight > at + view then
			scroller.CanvasPosition = Vector2.new(0, top + look.rowHeight - view + 4)
		end
	end

	chooseTab = function(newTab: Tab)
		if tab == newTab or data == nil then
			return
		end
		tab = newTab
		armed = nil
		rebuild()
		scroller.CanvasPosition = Vector2.zero
		reveal()
		showPick(true)
	end

	trade = function(row: Row)
		if busy then
			return
		end
		busy = true
		local kind = tab
		local intent = INTENTS[kind]
		local payload = if kind == "sell" then { shop = shop, serial = row.serial } else { shop = shop, item = row.item }
		hooks.request(intent, payload, function(ok: boolean, err: string?)
			busy = false
			armed = nil
			if data == nil or closing then
				return
			end
			if not ok then
				if err ~= "too fast" then
					hooks.say(REFUSALS[err or ""] or "That didn't work.")
				end
				return
			end
			if kind == "buy" then
				hooks.say(LINES.bought)
				bought.show(row.item, os.clock(), "bought")
			elseif kind == "make" then
				hooks.say(LINES.made)
				bought.show(row.item, os.clock(), "made")
			else
				hooks.say(string.format(LINES.sold, money(row.price)))
			end
		end)
	end

	action.Activated:Connect(function()
		if busy or bought.isOpen() then
			return
		end
		local v = verdict(current())
		if v.go then
			v.go()
		end
	end)

	bought = Bought.new(groups.centre, phone, function(choice: Bought.Pick)
		if choice == "close" then
			bought.hide()
			return
		end
		local row = current()
		if row == nil then
			bought.hide()
			return
		end
		bought.setBusy(true)
		hooks.equip(row.item, function(ok: boolean, err: string?)
			bought.setBusy(false)
			bought.hide()
			if not ok then
				hooks.say(REFUSALS[err or ""] or err or "That didn't work.")
			end
		end)
	end)

	return {
		sayPlace = look.say,
		open = function(newData: any, at: number)
			data = newData
			shop = newData.shop
			tab = if crafts() then "make" else "buy"
			picks = {}
			armed = nil
			busy = false
			closing = false
			openAt = at
			rebuild()
			scroller.CanvasPosition = Vector2.zero
			showPick(true)
		end,
		update = function(newData: any)
			if data == nil then
				return
			end
			data = newData
			rebuild()
			showPick(false)
		end,
		close = function()
			closing = true
			bought.hide()
		end,
		move = function(step: number)
			if bought.isOpen() or #rows == 0 then
				return
			end
			local at = 1
			for i, row in rows do
				if row.id == picks[tab] then
					at = i
				end
			end
			pick(rows[math.clamp(at + step, 1, #rows)].id)
			reveal()
		end,
		press = function()
			if bought.isOpen() then
				return
			end
			local v = verdict(current())
			if v.go and not busy then
				v.go()
			end
		end,
		tab = function(index: number)
			if not bought.isOpen() then
				local wanted = TAB_KEYS[index]
				if wanted and (wanted ~= "make" or crafts()) then
					chooseTab(wanted)
				end
			end
		end,
		back = function(): boolean
			if bought.isOpen() then
				bought.hide()
				return true
			end
			return false
		end,
		refreshBag = function()
			if data then
				sideFade.restyle(paintChips)
				showPick(false)
			end
		end,
		step = function(now: number, alpha: number)
			local shown = if openAt then Core.easeOut((now - openAt) / Layout.TIMES.bubbleIn) * alpha else 0
			sideFade.set(shown)
			lowFade.set(shown)
			bought.step(now, alpha)
			if alpha <= 0 and closing then
				data = nil
				openAt = nil
			end
		end,
	}
end

return Counter
