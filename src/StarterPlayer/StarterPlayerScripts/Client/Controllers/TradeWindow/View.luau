--!strict
--[[
	TradeWindow.View: the trade window, built once from the menu shell's kit
	(Glass.Pane, Tile, Buttons) and repainted from the server's Trade screen
	data. A private part of TradeWindow.

	  the header   TRADING WITH SAM, the close X
	  the offers   YOUR OFFER and SAM'S OFFER side by side, eight cells each,
	               the swap mark between; a side that confirmed says so and
	               its rim turns green, both turn gold while the lock runs
	  the bag      what you can trade, a scroll grid; a tap offers it
	  the footer   the hovered item's name, or what the trade waits on, and
	               one button: CONFIRM TRADE (gold), WAITING FOR SAM,
	               OFFER SOMETHING (off) or TRADING IN 3 (gold, the lock)

	  View.new(gui, hud, layout, hooks) -> View   hud: the HudLayout it's scaled by
	  v.show(data, now)   the Trade screen's data (Shared/Screens/Town)
	  v.hide()
	  v.step(now)         counts the lock down between the server's pushes
	  v.showBadge(on)     the gamepad's B on the X

	It opens and closes as the menu shell does: the window pops in and its
	content shows once it has. The scrim, gamepad B and the Roblox menu are
	TradeWindow's (Ui.WorldModal, as on the job board).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Rules = require(ReplicatedStorage.Shared.Trading.Rules)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Buttons = require(UiFolder.Glass.Buttons)
local Close = require(UiFolder.Glass.Close)
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local ItemArt = require(UiFolder.ItemArt)
local ItemIcons = require(UiFolder.ItemIcons)
local Pane = require(UiFolder.Glass.Pane)
local Tile = require(UiFolder.Glass.Tile)
local Tokens = require(UiFolder.Tokens)
local Layout = require(script.Parent.Layout)

local View = {}

local C = Core.C
local F = Core.F

local OPEN_FROM, CLOSE_TO = 0.95, 0.97 -- the menu shell's pop
local PANEL_GLASS = 0.4 -- the inventory page's inner plates
-- A side's rim: the plate's idle look, green once that side confirmed, gold while the lock runs.
local CONFIRMED_LOOK = Core.lookFrom("idle", { rim = C.good, rimA = 0.9 })
local LOCKING_LOOK = Core.lookFrom("idle", { rim = C.goldRim, rimA = 0.9 })
local PANEL_RADIUS_SHARE = 0.6 -- of the window's corners
local KICKER_TRACKING = 0.24
local TITLE_TRACKING = 0.1
local BUTTON_TRACKING = 0.12
local BUTTON_RADIUS = 14
local TILE_ROOM = 1.06 -- a scroll cell's share past its tile, so a hovered tile isn't clipped
local DEFAULT_RARITY = "Common"

export type Row = { serial: string, item: string, name: string, count: number }
export type Data = {
	with: string,
	youConfirmed: boolean,
	theyConfirmed: boolean,
	lock: number,
	locking: boolean,
	rev: number,
	mine: { Row },
	theirs: { Row },
	bag: { Row },
}
export type Hooks = {
	offer: (serial: string) -> (), -- a bag item was tapped
	takeBack: (serial: string) -> (), -- one of your offer's
	confirm: () -> (),
	close: () -> (),
}
export type View = {
	show: (data: Data, now: number) -> (),
	hide: () -> (),
	step: (now: number) -> (),
	showBadge: (on: boolean) -> (),
}

local LINES = {
	title = "Trading with %s",
	mine = "Your offer",
	theirs = "%s's offer",
	bag = "Your bag",
	bagNote = "Only what can be traded",
	confirmed = "Confirmed",
	empty = "Nothing in your bag can be traded.",
	rule = "Anything bought with Robux or Eagles can't be traded.",
	theyConfirmed = "%s confirmed. Check their offer, then confirm.",
	youConfirmed = "Any change clears both confirms.",
	locking = "Any change stops the trade.",
	confirm = "CONFIRM TRADE",
	waiting = "WAITING FOR %s",
	nothing = "OFFER SOMETHING",
	counting = "TRADING IN %d",
}

local function rarityOf(key: string): (Color3, number)
	local def = Items[key]
	local rarity = if def then def.rarity else DEFAULT_RARITY
	local colour = (Tokens.colour :: any)[rarity]
	return if typeof(colour) == "Color3" then colour else C.toneLight, Tile.RARITY_PIPS[rarity] or 1
end

local function tileView(row: Row): Tile.View
	local def = Items[row.item]
	local icon, tint = ItemIcons.of(row.item, def)
	local colour, pips = rarityOf(row.item)
	return {
		kind = "item",
		art = ItemArt.of(row.item),
		icon = icon,
		tint = tint,
		rarity = colour,
		pips = pips,
		count = if row.count > 1 then tostring(row.count) else nil,
	}
end

-- "Haversack  Rare bag  x2", the hovered item in the footer.
local function describe(row: Row): string
	local def = Items[row.item]
	local kind = if def then string.lower(def.slot or def.kind) else "item"
	local rarity = if def then def.rarity else DEFAULT_RARITY
	local count = if row.count > 1 then `  x{row.count}` else ""
	return `<b>{Core.escape(row.name)}</b>   {rarity} {kind}{count}`
end

local function text(parent: Instance, name: string, options: Core.TextOptions, w: number, h: number): Core.Text
	local t = Core.text(parent, name, options)
	t.label.Size = UDim2.fromOffset(w, h)
	return t
end

-- An offer's panel: the shell's glass plate, as the inventory page's inner boxes.
local function panel(parent: Instance, name: string, x: number, y: number, w: number, h: number, radius: number): Core.Plate
	local plate = Core.plate(parent, name, { radius = radius, glass = PANEL_GLASS, glow = false, z = 3 })
	Core.place(plate.root, x, y, w, h)
	return plate
end

-- Tiles laid in a grid by their centres (Glass.Tile's anchor), from the top left of `parent`.
local function cellCentre(grid: Layout.Grid, index: number): (number, number)
	local col = (index - 1) % grid.cols
	local row = (index - 1) // grid.cols
	local step = grid.tile + grid.gap
	return col * step + grid.tile / 2, row * step + grid.tile / 2
end

function View.new(gui: ScreenGui, hud: HudLayout.Layout, layout: Layout.Layout, hooks: Hooks): View
	local w, h = layout.window.X, layout.window.Y
	local pad = layout.pad
	local sizes = layout.text

	local group = HudLayout.group(gui, "centre", hud)
	group.Visible = false
	local window = Core.frame(group, "TradeWindow", 1)
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.fromOffset(w, h)
	Pane.build(window, { size = layout.window, radius = layout.radius, edge = layout.edge, folds = layout.folds, lineY = layout.lineY, solid = true })
	local pop = Instance.new("UIScale")
	pop.Parent = window
	-- Everything but the glass and the X: hidden while the window pops, so pushes never fight the fade.
	local content = Core.frame(window, "Content", 3)
	content.Size = UDim2.fromScale(1, 1)
	local fader = Core.fader(window, content)
	local alpha = Instance.new("NumberValue")
	alpha.Value = 1
	alpha.Changed:Connect(function(v: number)
		fader.set(v)
	end)

	-- Header ---------------------------------------------------------------------

	local rule = Core.rule(content, "Line", 1.5, nil, nil, 3)
	rule.root.AnchorPoint = Vector2.new(0, 0.5)
	rule.root.Position = UDim2.fromOffset(pad, layout.lineY)
	rule.layout(w - 2 * pad)
	local titleHeight = math.ceil(layout.title * 1.3)
	local title = text(content, "Title", {
		font = F.display,
		size = layout.title,
		colour = C.title,
		tracking = TITLE_TRACKING,
		caps = true,
		shadow = 0.55,
		alignX = Enum.TextXAlignment.Left,
		z = 3,
	}, w - 2 * pad - layout.close, titleHeight)
	title.label.AnchorPoint = Vector2.new(0, 0.5)
	title.label.Position = UDim2.fromOffset(pad, layout.lineY / 2)

	local closeButton = Close.new(window, layout.close, layout.closeRadius)
	local close = closeButton.root
	close.AnchorPoint = Vector2.new(1, 0.5)
	close.Position = UDim2.fromOffset(w - pad, layout.lineY / 2)
	close.ZIndex = 4 -- over the content frame
	close.Modal = true -- frees the mouse (aiming locks it to the centre), as the shell's
	close.Activated:Connect(hooks.close)

	-- Footer (built before the tiles, which write into its info line) -----------------

	local footer = layout.footer
	local info = text(content, "Info", {
		font = F.body,
		size = sizes.info,
		colour = C.toneLight,
		alignX = Enum.TextXAlignment.Left,
		z = 3,
	}, w - 2 * pad - footer.button.X - pad, footer.h)
	info.label.Position = UDim2.fromOffset(pad, footer.y)
	info.label.RichText = true
	info.label.TextWrapped = true

	local action = Instance.new("TextButton")
	action.Name = "Confirm"
	action.Text = ""
	action.AutoButtonColor = false
	action.BackgroundTransparency = 1
	action.ZIndex = 3
	action.AnchorPoint = Vector2.new(1, 0)
	action.Position = UDim2.fromOffset(w - pad, footer.y)
	action.Size = UDim2.fromOffset(footer.button.X, footer.button.Y)
	action.Parent = content
	local actionWords = text(action, "Words", {
		font = F.heading,
		size = sizes.button,
		colour = C.silverHi,
		tracking = BUTTON_TRACKING,
		z = 4,
	}, footer.button.X, footer.button.Y)
	local face = Buttons.face(action, actionWords.label, BUTTON_RADIUS)
	local actionKind: Buttons.Kind = "off"
	Core.pressable(action, 1.04, 0.96, function(on)
		face.paint(on and actionKind ~= "off")
	end)

	-- What the footer says when no item is under the pointer.
	local resting = LINES.rule
	local hoverRow: Row? = nil
	local function paintInfo()
		info.label.Text = if hoverRow then describe(hoverRow) else Core.escape(resting)
		info.label.TextColor3 = if hoverRow then C.text else C.toneLight
	end

	-- A tile that names its item in the footer while the pointer is on it.
	local function hoverable(tile: Tile.Tile, rowOf: () -> Row?)
		tile.root.MouseEnter:Connect(function()
			hoverRow = rowOf()
			paintInfo()
		end)
		tile.root.MouseLeave:Connect(function()
			hoverRow = nil
			paintInfo()
		end)
	end

	-- Offers -----------------------------------------------------------------------

	local offers = layout.offers
	local panelW = (w - 2 * pad - offers.gap) / 2
	local panelRadius = math.round(layout.radius * PANEL_RADIUS_SHARE)
	type Side = { panel: Core.Plate, kicker: Core.Text, count: Core.Text, status: Frame, tiles: { Tile.Tile }, rows: { Row } }
	local function side(name: string, x: number, mine: boolean): Side
		local p = panel(content, name, x, offers.y, panelW, offers.h, panelRadius)
		local headW = panelW - 2 * offers.inset
		local head = Core.frame(p.root, "Head", 4)
		Core.place(head, offers.inset, offers.inset, headW / 2, offers.head)
		local headList = Instance.new("UIListLayout")
		headList.FillDirection = Enum.FillDirection.Horizontal
		headList.VerticalAlignment = Enum.VerticalAlignment.Center
		headList.Padding = UDim.new(0, sizes.status)
		headList.SortOrder = Enum.SortOrder.LayoutOrder
		headList.Parent = head
		local kicker = text(head, "Kicker", {
			font = F.display,
			size = sizes.kicker,
			colour = C.gold,
			tracking = KICKER_TRACKING,
			caps = true,
			alignX = Enum.TextXAlignment.Left,
			z = 4,
		}, 0, offers.head)
		kicker.label.AutomaticSize = Enum.AutomaticSize.X
		kicker.label.LayoutOrder = 1
		local count = text(head, "Count", {
			font = F.bold,
			size = sizes.status,
			colour = C.toneLight,
			alignX = Enum.TextXAlignment.Left,
			z = 4,
		}, 0, offers.head)
		count.label.AutomaticSize = Enum.AutomaticSize.X
		count.label.LayoutOrder = 2

		local status = Core.frame(p.root, "Status", 4)
		status.AnchorPoint = Vector2.new(1, 0)
		status.Position = UDim2.fromOffset(panelW - offers.inset, offers.inset)
		status.Size = UDim2.fromOffset(headW / 2, offers.head)
		local statusList = Instance.new("UIListLayout")
		statusList.FillDirection = Enum.FillDirection.Horizontal
		statusList.HorizontalAlignment = Enum.HorizontalAlignment.Right
		statusList.VerticalAlignment = Enum.VerticalAlignment.Center
		statusList.Padding = UDim.new(0, math.round(sizes.status * 0.4))
		statusList.SortOrder = Enum.SortOrder.LayoutOrder
		statusList.Parent = status
		local tick = Core.icon(status, "check", math.round(sizes.status * 1.2), C.good, 4)
		tick.AnchorPoint = Vector2.zero
		tick.LayoutOrder = 1
		local said = Core.text(status, "Words", { font = F.bold, size = sizes.status, colour = C.good, tracking = 0.08, caps = true, z = 4 })
		said.label.AutomaticSize = Enum.AutomaticSize.X
		said.label.Size = UDim2.fromScale(0, 1)
		said.label.LayoutOrder = 2
		said.set(LINES.confirmed)

		local grid = offers.grid
		local gridW = grid.cols * grid.tile + (grid.cols - 1) * grid.gap -- under the kicker, as the bag's grid sits
		local holder = Core.frame(p.root, "Cells", 4)
		Core.place(holder, offers.inset, offers.inset + offers.head + (offers.h - 2 * offers.inset - offers.head - (grid.rows * grid.tile + (grid.rows - 1) * grid.gap)) / 2, gridW, grid.rows * grid.tile + (grid.rows - 1) * grid.gap)
		local s: Side = { panel = p, kicker = kicker, count = count, status = status, tiles = {}, rows = {} }
		for i = 1, Rules.MOST_PER_SIDE do
			local tile = Tile.new(holder, grid.tile, grid.radius)
			local cx, cy = cellCentre(grid, i)
			tile.root.Position = UDim2.fromOffset(cx, cy)
			hoverable(tile, function()
				return s.rows[i]
			end)
			if mine then
				tile.pressed(function()
					local row = s.rows[i]
					if row then
						hooks.takeBack(row.serial)
					end
				end)
			end
			s.tiles[i] = tile
		end
		return s
	end
	local mineSide = side("Mine", pad, true)
	local theirSide = side("Theirs", pad + panelW + offers.gap, false)
	local swap = Core.icon(content, "trade", offers.mark, C.silver, 3)
	swap.Position = UDim2.fromOffset(w / 2, offers.y + offers.h / 2)

	-- Bag --------------------------------------------------------------------------

	local bagLayout = layout.bag
	local bagKicker = text(content, "BagKicker", {
		font = F.display,
		size = sizes.kicker,
		colour = C.gold,
		tracking = KICKER_TRACKING,
		caps = true,
		alignX = Enum.TextXAlignment.Left,
		z = 3,
	}, w / 2, bagLayout.head)
	bagKicker.label.Position = UDim2.fromOffset(pad, bagLayout.y)
	bagKicker.set(LINES.bag)
	local bagNote = text(content, "BagNote", {
		font = F.body,
		size = sizes.status,
		colour = C.toneLight,
		alignX = Enum.TextXAlignment.Right,
		z = 3,
	}, w / 2 - pad, bagLayout.head)
	bagNote.label.AnchorPoint = Vector2.new(1, 0)
	bagNote.label.Position = UDim2.fromOffset(w - pad, bagLayout.y)
	bagNote.set(LINES.bagNote)

	local bagGrid = bagLayout.grid
	local room = math.ceil(bagGrid.tile * (TILE_ROOM - 1) / 2) -- the margin a hovered tile grows into
	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Bag"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.ScrollBarThickness = 4
	scroller.ScrollBarImageColor3 = C.silver
	scroller.ScrollBarImageTransparency = 0.4
	scroller.CanvasSize = UDim2.new()
	scroller.ZIndex = 3
	Core.place(scroller, pad - room, bagLayout.y + bagLayout.head, w - 2 * pad + 2 * room, bagLayout.h)
	scroller.Parent = content
	local emptyBag = text(content, "Empty", { font = F.body, size = sizes.info, colour = C.toneLight, z = 3 }, w - 2 * pad, bagLayout.h)
	emptyBag.label.Position = UDim2.fromOffset(pad, bagLayout.y + bagLayout.head)
	emptyBag.set(LINES.empty)

	local bagRows: { Row } = {}
	local bagTiles: { Tile.Tile } = {}
	-- Tiles are made as the bag grows and hidden as it shrinks, never churned.
	local function bagTile(i: number): Tile.Tile
		local tile = bagTiles[i]
		if tile == nil then
			tile = Tile.new(scroller, bagGrid.tile, bagGrid.radius)
			local cx, cy = cellCentre(bagGrid, i)
			tile.root.Position = UDim2.fromOffset(cx + room, cy + room)
			hoverable(tile, function()
				return bagRows[i]
			end)
			tile.pressed(function()
				local row = bagRows[i]
				if row then
					hooks.offer(row.serial)
				end
			end)
			bagTiles[i] = tile
		end
		return tile
	end

	-- Painting -----------------------------------------------------------------------

	local data: Data? = nil
	local lockEnds: number? = nil
	local turn = 0 -- counts opens and closes, so a delay left from an earlier one does nothing

	local function popIn()
		turn += 1
		local myTurn = turn
		fader.set(1) -- whole again before the looks are measured: a close may be part way
		group.Visible = true
		content.Visible = false
		fader.snapshot()
		fader.set(0)
		alpha.Value = 0
		pop.Scale = OPEN_FROM
		Core.tween(pop, Core.OPEN, { Scale = 1 })
		Core.tween(alpha, Core.OPEN, { Value = 1 })
		task.delay(Core.T.open, function()
			if turn == myTurn then
				content.Visible = true
			end
		end)
	end

	local function popOut()
		turn += 1
		local myTurn = turn
		content.Visible = false
		if alpha.Value >= 1 then
			fader.snapshot()
		end
		Core.tween(alpha, Core.CLOSE, { Value = 0 }) -- from wherever an opening got to
		Core.tween(pop, Core.CLOSE, { Scale = CLOSE_TO })
		task.delay(Core.T.close, function()
			if turn == myTurn then
				group.Visible = false
			end
		end)
	end

	local function paintSide(s: Side, rows: { Row }, confirmed: boolean, locking: boolean)
		s.rows = rows
		for i, tile in s.tiles do
			local row = rows[i]
			tile.set(if row then tileView(row) else { kind = "hollow" })
		end
		s.count.set(`{#rows}/{Rules.MOST_PER_SIDE}`)
		s.status.Visible = confirmed
		s.panel.setLook(if locking then LOCKING_LOOK elseif confirmed then CONFIRMED_LOOK else "idle")
	end

	local function paintAction(now: number)
		local d = data
		if d == nil then
			return
		end
		local label, kind
		if d.locking then
			local left = math.max(1, math.ceil((lockEnds or now) - now))
			label, kind = string.format(LINES.counting, left), "gold" :: Buttons.Kind
		elseif #d.mine + #d.theirs == 0 then
			label, kind = LINES.nothing, "off" :: Buttons.Kind
		elseif d.youConfirmed then
			label, kind = string.format(LINES.waiting, string.upper(d.with)), "off" :: Buttons.Kind
		else
			label, kind = LINES.confirm, "gold" :: Buttons.Kind
		end
		actionWords.set(label)
		if kind ~= actionKind then
			actionKind = kind
			face.set(kind)
		end
	end

	local function paintBag(rows: { Row })
		bagRows = rows
		for i, row in rows do
			local tile = bagTile(i)
			tile.root.Visible = true
			tile.set(tileView(row))
		end
		for i = #rows + 1, #bagTiles do
			bagTiles[i].root.Visible = false
		end
		local lines = math.max(1, math.ceil(#rows / bagGrid.cols))
		scroller.CanvasSize = UDim2.fromOffset(0, lines * (bagGrid.tile + bagGrid.gap) - bagGrid.gap + 2 * room)
		emptyBag.label.Visible = #rows == 0
	end

	action.Activated:Connect(function()
		local d = data
		if d and actionKind == "gold" and not d.locking then
			hooks.confirm()
		end
	end)

	return {
		show = function(newData: Data, now: number)
			local first = data == nil
			data = newData
			lockEnds = if newData.locking then now + newData.lock else nil
			title.set(string.format(LINES.title, newData.with))
			mineSide.kicker.set(LINES.mine)
			theirSide.kicker.set(string.format(LINES.theirs, newData.with))
			paintSide(mineSide, newData.mine, newData.youConfirmed, newData.locking)
			paintSide(theirSide, newData.theirs, newData.theyConfirmed, newData.locking)
			swap.ImageColor3 = if newData.locking then C.gold else C.silver
			paintBag(newData.bag)
			resting = if newData.locking then LINES.locking
				elseif newData.theyConfirmed and not newData.youConfirmed then string.format(LINES.theyConfirmed, newData.with)
				elseif newData.youConfirmed then LINES.youConfirmed
				else LINES.rule
			-- A row that left (taken back, traded away) can't stay named in the footer.
			hoverRow = nil
			paintInfo()
			paintAction(now)
			if first then
				scroller.CanvasPosition = Vector2.zero
				popIn()
			end
		end,
		hide = function()
			if data == nil then
				return
			end
			data = nil
			lockEnds = nil
			hoverRow = nil
			popOut()
		end,
		step = function(now: number)
			if data and data.locking then
				paintAction(now)
			end
		end,
		showBadge = closeButton.showBadge,
	}
end

return View
