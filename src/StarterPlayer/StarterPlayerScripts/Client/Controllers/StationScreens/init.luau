--!strict
--[[
	StationScreens (client)
	The trade stations' screens, drawn as on the approved Trade Screens Mock
	in place of their placeholder panels (ScreenController.claimScreen):
	  ClaimBoard     Mining's tree as a mine shaft
	  GunsmithBench  Work and Skills tabs; Gunsmithing's tree as a blueprint.
	                 It opens on Skills while there are points to spend.
	Each has the trade's badge, level and XP, the free points, the tree, and
	a card for the picked skill: tap a node to read it, hold the button to
	learn it (<Screen>.Learn to Server Stations, which sends the fresh tree).

	Closing: the X, gamepad B (sunk so it doesn't roll), Escape (it also
	opens the Roblox menu, which can't be stopped), or walking out of the
	station's reach. Landscape phones get the compact layout (short screens).

	Architecture: HUD, menus and touch controls.
	Network: through ScreenController (UiPush / UiIntents).

	To build:
	  [ ] The Work tab once crafting exists
	  [ ] Leatherworking and Apothecary benches (same layout, their own paper and props)
	  [ ] Gamepad selection of nodes (ScreenController's gamepad navigation)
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

local SCREENS = { "ClaimBoard", "GunsmithBench" }
local TABBED = { GunsmithBench = true } -- benches: Work and Skills
local COMPACT_BELOW = 520 -- px of screen height: landscape phones
local WIDE = Vector2.new(940, 600) -- the panel on bigger screens, at most
local WIDE_MARGIN = 120 -- px left round the panel on bigger screens
local LEAVE_SLACK = 2 -- studs past the station's reach before the screen closes
local INPUT_WAIT = 30 -- seconds to wait for the server-built movement inputs
local SCRIM = Color3.fromRGB(26, 17, 10)

type Open = { id: string, data: any, isSample: boolean, tab: "work" | "skills", selected: string? }

local controllers: any
local localPlayer = Players.LocalPlayer
local scrimGui: ScreenGui
local gui: ScreenGui
local root: Frame
local open: Open? = nil
local dropHold: () -> () = function() end
local closeContext: InputContext? = nil
local walkOff: RBXScriptConnection? = nil

local function dismiss()
	if open then
		controllers.ScreenController.dismiss(open.id)
	end
end

local function rowsOf(data: any): { [string]: Nodes.Row }
	local rows = {}
	for _, row in (if type(data.skills) == "table" then data.skills else {}) :: { any } do
		if type(row) == "table" and type(row.skill) == "string" and SkillTrees.nodes[row.skill] then
			rows[row.skill] = { skill = row.skill, rank = tonumber(row.rank) or 0, problem = row.problem }
		end
	end
	return rows
end

-- The node to show first: the first that can be learned now, else the first in the tree.
local function firstPick(trade: string, rows: { [string]: Nodes.Row }): string?
	local order = SkillTrees.trees[trade :: SkillTrees.TreeId].order
	for _, id in order do
		local row = rows[id]
		if row and Nodes.state(row) == "can" then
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

-- Chrome ----------------------------------------------------------------------------

local function plate(panel: Frame, title: string)
	local p = Draw.box(panel, "Plate", 0, 0, 0, 40, C.leather, 8)
	p.AnchorPoint = Vector2.new(0.5, 0.5)
	p.Position = UDim2.fromScale(0.5, 0)
	p.AutomaticSize = Enum.AutomaticSize.X
	Draw.corner(p, 2)
	Draw.stroke(p, C.ink, 2)
	local lip = Draw.box(p, "Lip", 0, 37, 0, 3, C.ink, 9)
	lip.Size = UDim2.new(1, 0, 0, 3)
	local word = Draw.text(p, "Title", string.upper(title), F.title, 19, C.textOnInk, 9)
	word.AutomaticSize = Enum.AutomaticSize.X
	word.Size = UDim2.new(0, 0, 1, -3)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 24)
	pad.PaddingRight = UDim.new(0, 24)
	pad.Parent = word
end

local function closeButton(parent: Frame, x: number, y: number, cap: string?)
	local b = Instance.new("TextButton")
	b.Name = "Close"
	b.Text = ""
	b.AutoButtonColor = false
	b.Modal = true -- frees the mouse (aiming locks it to the centre)
	b.Position = UDim2.fromOffset(x, y)
	b.Size = UDim2.fromOffset(44, 44)
	b.BackgroundColor3 = C.emberDeep
	b.BorderSizePixel = 0
	b.ZIndex = 10
	b.Parent = parent
	Draw.corner(b, 3)
	Draw.stroke(b, C.ink, 2)
	Draw.shadow(b, 4, 0.5)
	local lip = Draw.box(b, "Lip", 0, 41, 0, 3, C.ink, 11)
	lip.Size = UDim2.new(1, 0, 0, 3)
	local x1 = Draw.box(b, "X", 0, 0, 18, 18, nil, 11)
	x1.AnchorPoint = Vector2.new(0.5, 0.5)
	x1.Position = UDim2.new(0.5, 0, 0.5, -2)
	Ui.Icons.paint(x1, "close")
	b.Activated:Connect(dismiss)
	if cap then
		local key = Draw.tag(parent, "Key", cap, F.number, 12, C.textOnInk, 12)
		key.BackgroundColor3 = C.ink
		key.BackgroundTransparency = 0
		key.Position = UDim2.fromOffset(x - 14, y - 12) -- over the button's top-left corner
		Draw.corner(key, 2)
		Draw.stroke(key, C.brass, 1.5)
	end
end

-- The badge, "Mining 7" over its XP bar, and the free points.
local function header(panel: Frame, x: number, y: number, data: any, compact: boolean)
	local head = Draw.box(panel, "Header", x, y, 0, 0, nil, 4)
	head.AutomaticSize = Enum.AutomaticSize.XY
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, 12)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = head

	local badge = Draw.box(head, "Badge", 0, 0, 44, 44, C.ink, 5)
	badge.LayoutOrder = 1
	Draw.corner(badge)
	Draw.stroke(badge, C.sun, 3)
	Glyphs.forTrade(data.trade)(badge, 22, C.sun, 6)

	local words = Draw.box(head, "Level", 0, 0, 0, 0, nil, 5)
	words.AutomaticSize = Enum.AutomaticSize.XY
	words.LayoutOrder = 2
	local stack = Instance.new("UIListLayout")
	stack.Padding = UDim.new(0, 5)
	stack.SortOrder = Enum.SortOrder.LayoutOrder
	stack.Parent = words
	local name = tostring(data.name or SkillTrees.trees[data.trade].name)
	local level = Draw.text(words, "Words", `{name} {tonumber(data.level) or 1}`, F.title, 17, C.ink, 5)
	level.AutomaticSize = Enum.AutomaticSize.XY
	level.Size = UDim2.new()
	level.LayoutOrder = 1
	local barW = if compact then 120 else 180
	local track = Draw.box(words, "Xp", 0, 0, barW, 10, C.ink, 5)
	track.LayoutOrder = 2
	Draw.corner(track, 2)
	Draw.stroke(track, C.ink, 2)
	local xp, xpMax = tonumber(data.xp) or 0, tonumber(data.xpMax) or 0
	local share = if xpMax > 0 then math.clamp(xp / xpMax, 0, 1) else 1
	local fill = Draw.box(track, "Fill", 1, 1, math.max(0, (barW - 2) * share), 8, C.brass, 6)
	Draw.box(fill, "Lip", 0, 5, fill.Size.X.Offset, 3, C.brassDeep, 6)

	local points = tonumber(data.points) or 0
	local pill = Draw.tag(head, "Points", `<font color="#F2C14E">{points}</font> point{if points == 1 then "" else "s"}`, F.number, 14, C.textOnInk, 5)
	pill.BackgroundColor3 = C.ink
	pill.BackgroundTransparency = 0
	pill.LayoutOrder = 3
	Draw.corner(pill, 2)
	local pillPad = pill:FindFirstChildOfClass("UIPadding") :: UIPadding
	pillPad.PaddingLeft = UDim.new(0, 10)
	pillPad.PaddingRight = UDim.new(0, 10)
	pillPad.PaddingTop = UDim.new(0, 7)
	pillPad.PaddingBottom = UDim.new(0, 7)
end

local function tabs(panel: Frame, x: number, y: number, state: Open)
	local strip = Draw.box(panel, "Tabs", x, y, 0, 46, C.leather, 4)
	strip.AutomaticSize = Enum.AutomaticSize.X
	Draw.corner(strip, 3)
	Draw.stroke(strip, C.ink, 2)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 5)
	pad.PaddingRight = UDim.new(0, 5)
	pad.PaddingTop = UDim.new(0, 5)
	pad.Parent = strip
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.Padding = UDim.new(0, 4)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = strip
	for i, tab in { "work", "skills" } :: { "work" | "skills" } do
		local on = state.tab == tab
		local b = Instance.new("TextButton")
		b.Name = tab
		b.AutoButtonColor = false
		b.AutomaticSize = Enum.AutomaticSize.X
		b.Size = UDim2.fromOffset(0, 41)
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
		local tabPad = Instance.new("UIPadding")
		tabPad.PaddingLeft = UDim.new(0, 16)
		tabPad.PaddingRight = UDim.new(0, 16)
		tabPad.Parent = b
		b.Activated:Connect(function()
			if open and open.tab ~= tab then
				open.tab = tab
				StationScreens.redraw()
			end
		end)
	end
end

-- Screen ------------------------------------------------------------------------------

local function learn(state: Open, skill: string)
	controllers.ScreenController.request(`{state.id}.Learn`, { skill = skill }, function(ok, err)
		if not ok then
			controllers.ScreenController.toast(controllers.ScreenController.describe(`{state.id}.Learn`, err), "bad")
			if open == state then
				StationScreens.redraw()
			end
		end
	end)
end

function StationScreens.redraw()
	dropHold()
	dropHold = function() end
	for _, child in root:GetChildren() do
		child:Destroy()
	end
	local state = open
	if state == nil then
		return
	end
	local data = state.data
	local trade = tostring(data.trade)
	local tradeName = tostring(data.name or SkillTrees.trees[trade :: SkillTrees.TreeId].name)
	local view = root.AbsoluteSize
	if view.X < 1 then
		local camera = Workspace.CurrentCamera
		view = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	end
	local compact = view.Y < COMPACT_BELOW

	-- the panel: the whole safe area on a phone, centred and capped elsewhere
	local px, py, pw, ph
	if compact then
		px, py, pw, ph = 4, 26, view.X - 8, view.Y - 30
	else
		pw, ph = math.min(view.X - WIDE_MARGIN, WIDE.X), math.min(view.Y - WIDE_MARGIN, WIDE.Y)
		px, py = (view.X - pw) / 2, (view.Y - ph) / 2 + 10
	end
	local panel = Draw.box(root, "Panel", px, py, pw, ph, C.paper, 2)
	Draw.corner(panel, 3)
	Draw.stroke(panel, C.ink, 3)
	Draw.shadow(panel, 6, 0.4)
	local inner = Draw.box(panel, "Inner", 5, 5, pw - 10, ph - 10, nil, 2)
	Draw.corner(inner, 2)
	Draw.stroke(inner, C.leather, 1)
	Draw.studs(panel, 8)
	plate(panel, (Screens.get(state.id) :: Screens.Spec).title)
	if compact then
		closeButton(panel, pw - 54, 10, nil)
	else
		closeButton(panel, pw - 26, -18, keyCap())
	end

	local pad = if compact then 14 else 24
	local detW = if compact then 236 else 300
	local hx, hy = pad, if compact then 18 else 30
	header(panel, hx, hy, data, compact)

	local ax, ay
	local detailsY
	if TABBED[state.id] then
		local ty = hy + (if compact then 48 else 62)
		tabs(panel, hx, ty, state)
		ax, ay = hx, ty + 46
		detailsY = if compact then ty else hy -- a phone's close button sits in the top corner
	else
		ax, ay = hx, hy + (if compact then 48 else 66)
		detailsY = if compact then ay else hy
	end
	local aw, ah = pw - pad * 3 - detW, ph - pad - ay
	local area = Draw.box(panel, "Tree", ax, ay, aw, ah, C.inkSoft, 3)
	area.ClipsDescendants = true
	Draw.stroke(area, C.ink, 2)

	local rows = rowsOf(data)
	if state.selected == nil or rows[state.selected] == nil then
		state.selected = firstPick(trade, rows)
	end
	local ctx: Trees.Context = {
		trade = trade,
		tradeName = tradeName,
		level = tonumber(data.level) or 1,
		rows = rows,
		selected = state.selected,
		select = function(id)
			if open == state and state.selected ~= id then
				state.selected = id
				StationScreens.redraw()
			end
		end,
		compact = compact,
	}
	local shaft, blueprint = TradeLayouts.shaft[trade], TradeLayouts.blueprint[trade]
	if TABBED[state.id] and state.tab == "work" then
		area.BackgroundColor3 = C.paperShade
		local note = Draw.text(area, "Note", "Making and repairing guns opens here once crafting is built.", F.flavour, 16, C.inkSoft, 4)
		note.Size = UDim2.new(1, -40, 1, 0)
		note.Position = UDim2.fromOffset(20, 0)
		note.TextWrapped = true
	elseif shaft then
		Trees.shaft(area, Vector2.new(aw, ah), shaft, ctx)
	elseif blueprint then
		Trees.blueprint(area, Vector2.new(aw, ah), blueprint, ctx)
	else
		warn(`StationScreens: no layout for {trade}`)
	end

	local picked = state.selected
	if picked then
		local spot = if blueprint then blueprint.spots[picked] else nil
		dropHold = Details.draw(panel, ax + aw + pad, detailsY, detW, ph - pad - detailsY, {
			row = rows[picked] or { skill = picked, rank = 0, problem = "level too low" },
			tradeName = tradeName,
			compact = compact,
			recipeLine = spot ~= nil and spot.square == true,
			onLearn = function()
				learn(state, picked)
			end,
		})
	end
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
		if body == nil or not body:IsA("BasePart") then
			dismiss()
		elseif (body.Position - state.data.station).Magnitude > ProfessionsTable.STATION_REACH + LEAVE_SLACK then
			dismiss()
		end
	end)
end

local function show(id: string, data: any, isSample: boolean)
	local fresh = open == nil or open.id ~= id
	if fresh then
		local points = tonumber(data.points) or 0
		open = { id = id, data = data, isSample = isSample, tab = if points > 0 then "skills" else "work", selected = nil }
		scrimGui.Enabled = true
		gui.Enabled = true
		if closeContext then
			closeContext.Enabled = true
		end
		watchWalkOff()
	else
		local state = open :: Open
		state.data, state.isSample = data, isSample
	end
	StationScreens.redraw()
end

local function hide(id: string)
	if open == nil or open.id ~= id then
		return
	end
	open = nil
	StationScreens.redraw()
	scrimGui.Enabled = false
	gui.Enabled = false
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

local function makeGui(name: string, order: number, insets: Enum.ScreenInsets): ScreenGui
	local g = Instance.new("ScreenGui")
	g.Name = name
	g.ResetOnSpawn = false
	g.DisplayOrder = order
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.ScreenInsets = insets
	g.Enabled = false
	g.Parent = localPlayer:WaitForChild("PlayerGui")
	return g
end

function StationScreens.init(registry)
	controllers = registry
end

function StationScreens.start()
	-- the scrim covers the whole screen and catches taps meant for the world under it
	scrimGui = makeGui("StationScrim", 11, Enum.ScreenInsets.None)
	local scrim = Instance.new("TextButton")
	scrim.Name = "Scrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.BackgroundColor3 = SCRIM
	scrim.BackgroundTransparency = 0.55
	scrim.BorderSizePixel = 0
	scrim.Selectable = false
	scrim.Parent = scrimGui

	gui = makeGui("StationScreen", 12, Enum.ScreenInsets.CoreUISafeInsets)
	root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if open then
			StationScreens.redraw()
		end
	end)

	for _, id in SCREENS do
		controllers.ScreenController.claimScreen(id, {
			root = root,
			show = function(data, isSample)
				show(id, data, isSample)
			end,
			hide = function()
				hide(id)
			end,
		})
	end
	GuiService.MenuOpened:Connect(dismiss)
	task.spawn(bindClose)
end

return StationScreens
