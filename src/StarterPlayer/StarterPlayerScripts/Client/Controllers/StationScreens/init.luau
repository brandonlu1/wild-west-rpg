--!strict
--[[
	StationScreens (client)
	The trade stations' screens, drawn as on the approved Trade Screens Mock
	in place of their placeholder panels (ScreenController.claimScreen):
	every profession whose station has a screen (Tables/Professions tag).
	  Mining's claim board  its tree as a mine shaft
	  a bench               Work and Skills tabs; its tree as a blueprint.
	                        It opens on Skills while there are points to spend.
	Each has the trade's badge, level and XP, the free points, the tree, and
	a card for the picked skill: tap a node to read it, hold the button to
	learn it (<Screen>.Learn to Server Stations, which sends the fresh tree).
	A tap only moves the focus ring and redraws the card; new data, a tab or
	a new screen size redraws the whole screen.

	Closing: the X, gamepad B (sunk so it doesn't roll), Escape (it also
	opens the Roblox menu, which can't be stopped), or walking out of the
	station's reach. Landscape phones get the compact layout (short screens).

	Architecture: HUD, menus and touch controls.
	Network: through ScreenController (UiPush / UiIntents).

	To build:
	  [ ] The Work tab once crafting exists
	  [ ] Gamepad selection of nodes, and B / Escape for every screen: both belong
	      in ScreenController's gamepad navigation (its To build list)
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Movement = require(ReplicatedStorage.Shared.Movement)
local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)
local Screens = require(ReplicatedStorage.Shared.Screens)
local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local TradeLayouts = require(ReplicatedStorage.Shared.Screens.TradeLayouts)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Details = require(script.Details)
local Draw = require(script.Draw)
local Glyphs = require(script.Glyphs)
local Nodes = require(script.Nodes)
local Trees = require(script.Trees)

local StationScreens = {}

StationScreens.Needs = { "ScreenController" }

local C, F = Draw.C, Draw.F

local COMPACT_BELOW = 520 -- px of screen height: landscape phones
local METRICS = {
	compact = { pad = 14, details = 236, headTop = 18, treeBelowHead = 48, tabsBelowHead = 48, xpBar = 120 },
	wide = { pad = 24, details = 300, headTop = 30, treeBelowHead = 66, tabsBelowHead = 62, xpBar = 180 },
}
local WIDE_MAX = Vector2.new(940, 600) -- the panel on bigger screens, at most
local WIDE_MARGIN = 120 -- px left round the panel on bigger screens
local PHONE_INSET = Vector2.new(4, 26) -- the panel's corner in a phone's safe area (26: room for the plate)
local TAB_TOP = 5 -- px of leather above the tabs
local TAB_HEIGHT = TAB_TOP + 44 -- a 44 px touch target
local CLOSE_SIZE = 44
local BADGE_SIZE = 44
local BADGE_RING = 3
local XP_HEIGHT = 10
local BAR_INSET = 3 -- the fill inside the track, as Surfaces.bar has it
local INPUT_WAIT = 30 -- seconds to wait for the server-built movement inputs
local SCRIM = Color3.fromRGB(26, 17, 10)
local SCRIM_SEE_THROUGH = 0.55

type Tab = "work" | "skills"
type Open = { id: string, trade: string, data: any, tab: Tab, selected: string? }
type Built = {
	size: Vector2,
	panel: Frame,
	area: Frame,
	spots: { [string]: Trees.Spot },
	rows: { [string]: Nodes.Row },
	detailsRect: Rect,
	focus: { Frame },
	card: Details.Card?,
}

local controllers: any
local localPlayer = Players.LocalPlayer
local tradeOfScreen: { [string]: string } = {}
local scrimGui: ScreenGui
local root: Frame
local open: Open? = nil
local built: Built? = nil
local closeContext: InputContext? = nil
local walkOff: RBXScriptConnection? = nil

local function dismiss()
	if open then
		controllers.ScreenController.dismiss(open.id)
	end
end

local function isBench(trade: string): boolean
	return ProfessionsTable.INFO[trade :: ProfessionsTable.Id].bench
end

-- Every skill of the tree, from the server's rows (one it left out reads as locked).
local function rowsOf(trade: string, data: any): { [string]: Nodes.Row }
	local sent = {}
	for _, row in (if type(data.skills) == "table" then data.skills else {}) :: { any } do
		if type(row) == "table" and type(row.skill) == "string" then
			sent[row.skill] = row
		end
	end
	local rows = {}
	for _, id in SkillTrees.trees[trade :: SkillTrees.TreeId].order do
		local row = sent[id]
		rows[id] = if row
			then { skill = id, rank = tonumber(row.rank) or 0, problem = row.problem }
			else { skill = id, rank = 0, problem = "level too low" }
	end
	return rows
end

-- The node to show first: the first that can be learned now, else the first in the tree.
local function firstPick(trade: string, rows: { [string]: Nodes.Row }): string
	local order = SkillTrees.trees[trade :: SkillTrees.TreeId].order
	for _, id in order do
		if Nodes.state(rows[id]) == "can" then
			return id
		end
	end
	return order[1]
end

local function keyCap(): string?
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return nil
	elseif string.find(last.Name, "Gamepad") then
		return "B"
	end
	return "Esc"
end

local function clear()
	if built and built.card then
		built.card.reset()
	end
	built = nil
	for _, child in root:GetChildren() do
		child:Destroy()
	end
end

local redraw: () -> () -- the whole screen (below)

-- Chrome ----------------------------------------------------------------------------

local function plate(panel: Frame, title: string)
	local p = Draw.box(panel, "Plate", 0, 0, 0, 40, nil, 8)
	p.AnchorPoint = Vector2.new(0.5, 0.5)
	p.Position = UDim2.fromScale(0.5, 0)
	p.AutomaticSize = Enum.AutomaticSize.X
	Ui.Face.paint(p, "panelHeader", 0)
	local word = Draw.text(p, "Title", string.upper(title), F.title, 19, C.textOnInk, 9)
	word.AutomaticSize = Enum.AutomaticSize.X
	word.Size = UDim2.new(0, 0, 1, -3)
	Draw.pad(word, 24, 0)
end

local function closeButton(panel: Frame, x: number, y: number, cap: string?)
	local b = Instance.new("TextButton")
	b.Name = "Close"
	b.Text = ""
	b.AutoButtonColor = false
	b.BackgroundTransparency = 1
	b.Modal = true -- frees the mouse (aiming locks it to the centre)
	b.Position = UDim2.fromOffset(x, y)
	b.Size = UDim2.fromOffset(CLOSE_SIZE, CLOSE_SIZE)
	b.ZIndex = 10
	b.Parent = panel
	Ui.Face.paint(b, "button", 0):set("danger")
	local x1 = Draw.box(b, "X", 0, 0, 18, 18, nil, 11)
	x1.AnchorPoint = Vector2.new(0.5, 0.5)
	x1.Position = UDim2.new(0.5, 0, 0.5, -2)
	Ui.Icons.paint(x1, "close")
	b.Activated:Connect(dismiss)
	if cap then
		local key = Draw.box(panel, "Key", x - 14, y - 12, 0, 0, nil, 12) -- over the button's top-left corner
		key.AutomaticSize = Enum.AutomaticSize.XY
		Ui.Face.paint(key, "slotKey", 0)
		Draw.tag(key, "Cap", cap, F.number, 12, C.textOnInk, 13)
	end
end

-- The badge, "Mining 7" over its XP bar, and the free points.
local function header(panel: Frame, x: number, y: number, trade: string, tradeName: string, data: any, xpBar: number)
	local head = Draw.box(panel, "Header", x, y, 0, 0, nil, 4)
	head.AutomaticSize = Enum.AutomaticSize.XY
	Draw.list(head, true, 12, nil, Enum.VerticalAlignment.Center)

	Glyphs.badge(head, trade, BADGE_SIZE, BADGE_RING, 5).LayoutOrder = 1

	local words = Draw.box(head, "Level", 0, 0, 0, 0, nil, 5)
	words.AutomaticSize = Enum.AutomaticSize.XY
	words.LayoutOrder = 2
	Draw.list(words, false, 5)
	local level = Draw.text(words, "Words", `{tradeName} {tonumber(data.level) or 1}`, F.title, 17, C.ink, 5)
	level.AutomaticSize = Enum.AutomaticSize.XY
	level.Size = UDim2.new()
	level.LayoutOrder = 1
	-- the kit's XP bar rows, drawn still: Surfaces.bar shows a loss from full when it's new, every redraw
	local track = Draw.box(words, "Xp", 0, 0, xpBar, XP_HEIGHT, nil, 5)
	track.LayoutOrder = 2
	Ui.Face.paint(track, "barTrack", 0)
	local xpMax = tonumber(data.xpMax) or 0
	local share = if xpMax > 0 then math.clamp((tonumber(data.xp) or 0) / xpMax, 0, 1) else 1 -- full at the cap
	local fill = Draw.box(track, "Fill", BAR_INSET, BAR_INSET, (xpBar - 2 * BAR_INSET) * share, XP_HEIGHT - 2 * BAR_INSET, nil, 6)
	Ui.Face.paint(fill, "barFillXp", 0)

	local points = tonumber(data.points) or 0
	local pill = Draw.tag(head, "Points", `<font color="#{C.sun:ToHex()}">{points}</font> point{if points == 1 then "" else "s"}`, F.number, 14, C.textOnInk, 5, 10, 7)
	pill.BackgroundColor3 = C.ink
	pill.BackgroundTransparency = 0
	pill.LayoutOrder = 3
	Draw.corner(pill, 2)
end

local function tabs(panel: Frame, x: number, y: number, state: Open)
	local strip = Draw.box(panel, "Tabs", x, y, 0, TAB_HEIGHT, C.leather, 4)
	strip.AutomaticSize = Enum.AutomaticSize.X
	Draw.corner(strip, 3)
	Draw.stroke(strip, C.ink, 2)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 5)
	pad.PaddingRight = UDim.new(0, 5)
	pad.PaddingTop = UDim.new(0, TAB_TOP)
	pad.Parent = strip
	Draw.list(strip, true, 4)
	for i, tab in { "work", "skills" } :: { Tab } do
		local on = state.tab == tab
		local b = Instance.new("TextButton")
		b.Name = tab
		b.AutoButtonColor = false
		b.AutomaticSize = Enum.AutomaticSize.X
		b.Size = UDim2.fromOffset(0, TAB_HEIGHT - TAB_TOP)
		b.BackgroundColor3 = if on then C.paper else C.inkSoft
		b.BorderSizePixel = 0
		b.FontFace = F.heading
		b.TextSize = 14
		b.TextColor3 = if on then C.ink else C.textOnInk
		b.Text = string.upper(tab)
		b.LayoutOrder = i
		b.ZIndex = 5
		b.Parent = strip
		Draw.corner(b, 2)
		Draw.stroke(b, C.ink, 2)
		Draw.pad(b, 16, 0)
		b.Activated:Connect(function()
			if open == state and state.tab ~= tab then
				state.tab = tab
				redraw()
			end
		end)
	end
end

-- The picked skill: its focus ring on the tree and its card ----------------------------

local function learn(state: Open, skill: string)
	local intent = `{state.id}.Learn`
	controllers.ScreenController.request(intent, { skill = skill }, function(ok, err)
		if not ok then
			controllers.ScreenController.toast(controllers.ScreenController.describe(intent, err), "bad")
			if open == state and built and built.card then
				built.card.reset()
			end
		end
	end)
end

local function pick(state: Open, layout: Built, id: string)
	for _, frame in layout.focus do
		frame:Destroy()
	end
	layout.focus = {}
	if layout.card then
		layout.card.reset()
		layout.card.root:Destroy()
		layout.card = nil
	end
	local spot = layout.spots[id]
	if spot then
		layout.focus = Nodes.focus(layout.area, spot.at, spot.square, 4)
	end
	local r = layout.detailsRect
	layout.card = Details.draw(layout.panel, r.Min.X, r.Min.Y, r.Width, r.Height, {
		row = layout.rows[id],
		tradeName = tostring(state.data.name or SkillTrees.trees[state.trade :: SkillTrees.TreeId].name),
		compact = layout.size.Y < COMPACT_BELOW,
		recipeLine = spot ~= nil and spot.square,
		onLearn = function()
			learn(state, id)
		end,
	})
end

-- The whole screen ----------------------------------------------------------------------

local function sizeNow(): Vector2
	local view = root.AbsoluteSize
	if view.X >= 1 then
		return view
	end
	local camera = Workspace.CurrentCamera
	return if camera then camera.ViewportSize else Vector2.new(1280, 720)
end

function redraw()
	clear()
	local state = open
	if state == nil then
		return
	end
	local data, trade = state.data, state.trade
	local tradeName = tostring(data.name or SkillTrees.trees[trade :: SkillTrees.TreeId].name)
	local view = sizeNow()
	local compact = view.Y < COMPACT_BELOW
	local m = if compact then METRICS.compact else METRICS.wide

	-- the panel: the whole safe area on a phone, centred and capped elsewhere
	local px, py, pw, ph
	if compact then
		px, py, pw, ph = PHONE_INSET.X, PHONE_INSET.Y, view.X - 2 * PHONE_INSET.X, view.Y - PHONE_INSET.Y - PHONE_INSET.X
	else
		pw, ph = math.min(view.X - WIDE_MARGIN, WIDE_MAX.X), math.min(view.Y - WIDE_MARGIN, WIDE_MAX.Y)
		px, py = (view.X - pw) / 2, (view.Y - ph) / 2 + 10
	end
	local panel = Draw.box(root, "Panel", px, py, pw, ph, nil, 2)
	Ui.Face.paint(panel, "panel", 0)
	plate(panel, (Screens.get(state.id) :: Screens.Spec).title)
	if compact then
		closeButton(panel, pw - CLOSE_SIZE - 10, 10, nil)
	else
		closeButton(panel, pw - 26, -18, keyCap())
	end

	local hx, hy = m.pad, m.headTop
	header(panel, hx, hy, trade, tradeName, data, m.xpBar)
	local ay, detailsY
	if isBench(trade) then
		local ty = hy + m.tabsBelowHead
		tabs(panel, hx, ty, state)
		ay = ty + TAB_HEIGHT
		detailsY = if compact then ty else hy -- a phone's close button sits in the top corner
	else
		ay = hy + m.treeBelowHead
		detailsY = if compact then ay else hy
	end
	local aw, ah = pw - m.pad * 3 - m.details, ph - m.pad - ay
	local area = Draw.box(panel, "Tree", hx, ay, aw, ah, C.inkSoft, 3)
	area.ClipsDescendants = true
	Draw.stroke(area, C.ink, 2)

	local rows = rowsOf(trade, data)
	local ctx: Trees.Context = {
		tradeName = tradeName,
		level = tonumber(data.level) or 1,
		rows = rows,
		select = function(id)
			if open == state and built and state.selected ~= id then
				state.selected = id
				pick(state, built, id)
			end
		end,
		compact = compact,
	}
	local spots = {}
	local shaft, blueprint = TradeLayouts.shaft[trade], TradeLayouts.blueprint[trade]
	if state.tab == "work" then
		area.BackgroundColor3 = C.paperShade
		local note = Draw.text(area, "Note", "Crafting opens here once it's built.", F.flavour, 16, C.inkSoft, 4)
		note.Size = UDim2.new(1, -40, 1, 0)
		note.Position = UDim2.fromOffset(20, 0)
		note.TextWrapped = true
	elseif shaft then
		spots = Trees.shaft(area, Vector2.new(aw, ah), shaft, ctx)
	elseif blueprint then
		spots = Trees.blueprint(area, Vector2.new(aw, ah), blueprint, ctx)
	else
		warn(`StationScreens: no layout for {trade}`)
	end

	local layout: Built = {
		size = view,
		panel = panel,
		area = area,
		spots = spots,
		rows = rows,
		detailsRect = Rect.new(hx + aw + m.pad, detailsY, hx + aw + m.pad + m.details, ph - m.pad),
		focus = {},
		card = nil,
	}
	built = layout
	if state.selected == nil then
		state.selected = firstPick(trade, rows)
	end
	pick(state, layout, state.selected :: string)
end

-- Open and close ------------------------------------------------------------------------

local function watchWalkOff()
	if walkOff then
		walkOff:Disconnect()
	end
	walkOff = RunService.Heartbeat:Connect(function()
		local state = open
		if state == nil or typeof(state.data.station) ~= "Vector3" then
			return
		end
		local character = localPlayer.Character
		local body = character and character:FindFirstChild("HumanoidRootPart")
		local gone = body == nil or not body:IsA("BasePart")
		-- the server's own reach, so the screen never outlives the server's yes
		if gone or ((body :: BasePart).Position - state.data.station).Magnitude > ProfessionsTable.STATION_REACH then
			dismiss()
		end
	end)
end

local function show(id: string, data: any)
	local state = open
	if state and state.id == id then
		state.data = data
	else
		local trade = tradeOfScreen[id]
		local points = tonumber(data.points) or 0
		open = { id = id, trade = trade, data = data, tab = if isBench(trade) and points == 0 then "work" else "skills", selected = nil }
		scrimGui.Enabled = true
		root.Visible = true
		if closeContext then
			closeContext.Enabled = true
		end
		watchWalkOff()
	end
	redraw()
end

local function hide(id: string)
	if open == nil or open.id ~= id then
		return
	end
	open = nil
	clear()
	scrimGui.Enabled = false
	root.Visible = false
	if closeContext then
		closeContext.Enabled = false
	end
	if walkOff then
		walkOff:Disconnect()
		walkOff = nil
	end
end

-- Gamepad B closes, in a context above the movement inputs that sinks B so it doesn't roll.
local function bindClose()
	local roll = Movement.Inputs.waitFor(localPlayer, "Roll", INPUT_WAIT)
	local play = roll and roll.Parent
	if play == nil or not play:IsA("InputContext") then
		warn("StationScreens: no movement inputs; gamepad B won't close a station")
		return
	end
	local context = Instance.new("InputContext")
	context.Name = "StationScreen"
	context.Priority = play.Priority + 1
	context.Sink = true
	context.Enabled = open ~= nil
	local action = Instance.new("InputAction")
	action.Name = "Close"
	action.Type = Enum.InputActionType.Bool
	action.Parent = context
	local binding = Instance.new("InputBinding")
	binding.KeyCode = Enum.KeyCode.ButtonB
	binding.Parent = action
	action.Pressed:Connect(dismiss)
	context.Parent = play.Parent
	closeContext = context
end

function StationScreens.init(registry)
	controllers = registry
	local host: ScreenGui? = nil
	for _, trade in ProfessionsTable.LIST do
		local id = ProfessionsTable.INFO[trade].tag
		if Screens.get(id) then
			tradeOfScreen[id] = trade
			host = controllers.ScreenController.claimScreen(id, {
				show = function(data)
					show(id, data)
				end,
				hide = function()
					hide(id)
				end,
			})
		end
	end
	assert(host, "StationScreens: no station screens in Shared/Screens")
	root = Instance.new("Frame")
	root.Name = "StationScreen"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false
	root.Parent = host

	-- the scrim covers the whole screen just under the screen layer and catches taps meant for the world
	scrimGui = Instance.new("ScreenGui")
	scrimGui.Name = "StationScrim"
	scrimGui.ResetOnSpawn = false
	scrimGui.DisplayOrder = host.DisplayOrder - 1
	scrimGui.ScreenInsets = Enum.ScreenInsets.None
	scrimGui.Enabled = false
	local scrim = Instance.new("TextButton")
	scrim.Name = "Scrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.BackgroundColor3 = SCRIM
	scrim.BackgroundTransparency = SCRIM_SEE_THROUGH
	scrim.BorderSizePixel = 0
	scrim.Selectable = false
	scrim.Parent = scrimGui
end

function StationScreens.start()
	scrimGui.Parent = localPlayer:WaitForChild("PlayerGui")
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if open and built and built.size ~= root.AbsoluteSize then
			redraw()
		end
	end)
	GuiService.MenuOpened:Connect(dismiss)
	task.spawn(bindClose)
end

return StationScreens
