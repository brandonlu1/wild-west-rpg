--!strict
--[[
	Glass.Window: the menu shell's window (style A): Glass.Pane's layers, a
	header with the tab's title, the tab row between key badges, the close
	button, and a rule whose gold star slides under the chosen tab. Use it
	through Ui.Glass; ScreenController's Shell owns one.

	  Window.new(parent, geometry) -> window
	  window.setTabs({ {id, title, icon} })   rebuilds the row
	  window.select(id, animate)              the title, tab and star follow
	  window.onTab(fn(id))                     a tab was clicked
	  window.setKeys("keyboard" | "gamepad" | "none")
	  window.step(now)                         the chosen tab's breathing glow
	  window.content                           where the tab's page goes
	  window.close                             the close button (Shell wires it)
]]

local Core = require(script.Parent.Core)
local Pane = require(script.Parent.Pane)

local Window = {}

local C = Core.C
local F = Core.F
local plateArt = Core.Art.plate

export type Geometry = {
	size: Vector2,
	pad: number,
	radius: number,
	controlRadius: number,
	tab: { w: number, h: number, gap: number, top: number },
	labels: boolean,
	icon: number,
	labelSize: number,
	close: number,
	closeGap: number,
	keys: { keyboard: number, gamepad: number, h: number, gap: number, text: number }?,
	lineY: number,
	contentTop: number,
	contentBottom: number,
	folds: Vector2,
	edge: number,
	twinkle: { x: number, y: number, size: number },
	star: number, -- the title star's height
	starGap: number,
	titleSize: number,
	marker: number, -- the rule's star height
	markerGap: number,
}

export type Tab = { id: string, title: string, icon: string }

export type Window = {
	root: Frame,
	content: Frame,
	close: TextButton,
	setTabs: (tabs: { Tab }) -> (),
	select: (id: string, animate: boolean) -> (),
	onTab: (fn: (id: string) -> ()) -> (),
	setKeys: (mode: string) -> (),
	step: (now: number) -> (),
}

local TAB_FILL = { idle = 0.07, chosen = 0.1 }
local TAB_RIM = { idle = 0.3, chosen = 0.9 }
local TAB_GLOW = 0.42
local BREATH_LOW, BREATH_HIGH, BREATH_SECONDS = 0.45, 0.9, 1
local RUNNER_SECONDS = 3 -- the light running round the chosen tab's rim
local CLOSE_FILL, CLOSE_RIM, CLOSE_GLOW = 0.06, 0.38, 0.42
local LABEL_GAP = 8

type TabView = {
	id: string,
	title: string,
	button: TextButton,
	fill: ImageLabel,
	rim: ImageLabel,
	glow: ImageLabel,
	runner: ImageLabel,
	runnerGradient: UIGradient,
	icon: ImageLabel,
	label: TextLabel?,
	hover: boolean,
}

function Window.new(parent: Instance, g: Geometry): Window
	local w, h = g.size.X, g.size.Y
	local root = Core.frame(parent, "Window", 1)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Size = UDim2.fromOffset(w, h)
	Pane.build(root, { size = g.size, radius = g.radius, edge = g.edge, folds = g.folds, lineY = g.lineY, twinkle = g.twinkle })

	local headerY = g.tab.top + g.tab.h / 2

	-- Title: a gold star and the tab's name.
	local titleStar = Core.sprite(root, "star", g.star, C.gold, 3)
	local starWidth = g.star * 0.86
	titleStar.Position = UDim2.fromOffset(g.pad + starWidth / 2, headerY)
	local title = Core.text(root, "Title", {
		font = F.display,
		size = g.titleSize,
		colour = C.title,
		tracking = 0.1,
		caps = true,
		alignX = Enum.TextXAlignment.Left,
		shadow = 0.55,
		z = 3,
	})
	title.label.AnchorPoint = Vector2.new(0, 0.5)
	title.label.Position = UDim2.fromOffset(g.pad + starWidth + g.starGap, headerY)
	title.label.Size = UDim2.fromOffset(w * 0.4, g.titleSize * 1.3)

	-- Close.
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Text = ""
	close.AutoButtonColor = false
	close.BackgroundTransparency = 1
	close.ZIndex = 3
	Core.place(close, w - g.pad - g.close, headerY - g.close / 2, g.close, g.close)
	close.Parent = root
	local closeGlow = Core.slice(close, plateArt, "glow", g.controlRadius, C.warn, 1, 3)
	local closeFill = Core.slice(close, plateArt, "fill", g.controlRadius, C.silver, 1 - CLOSE_FILL, 3)
	local closeRim = Core.slice(close, plateArt, "rim", g.controlRadius, C.silver, Core.rimTransparency(CLOSE_RIM, g.controlRadius / plateArt.big, 1), 3)
	local cross = Core.sprite(close, "cross", g.close * 0.6, C.silverHi, 4)
	cross.Position = UDim2.fromScale(0.5, 0.5)
	cross.Rotation = 45
	Core.pressable(close, 1.06, 0.96, function(on)
		cross.ImageColor3 = if on then C.white else C.silverHi
		closeRim.ImageColor3 = if on then C.warn else C.silver
		closeGlow.ImageTransparency = if on then 1 - CLOSE_GLOW else 1
		closeFill.ImageTransparency = 1 - CLOSE_FILL
	end)
	local closeBadge = Core.frame(close, "PadB", 5)
	closeBadge.AnchorPoint = Vector2.new(0, 1)
	closeBadge.Position = UDim2.new(0, -9, 1, 9)
	closeBadge.Size = UDim2.fromOffset(22, 22)
	closeBadge.BackgroundTransparency = 0
	closeBadge.BackgroundColor3 = C.cream
	Core.corner(closeBadge)
	local closeBadgeText = Core.text(closeBadge, "Label", { font = F.bold, size = 12, colour = C.onCream, z = 5 })
	closeBadgeText.label.Size = UDim2.fromScale(1, 1)
	closeBadgeText.set("B")
	closeBadge.Visible = false

	-- The tab row, right-aligned before the close button.
	local row = Core.frame(root, "Tabs", 3)
	row.AnchorPoint = Vector2.new(1, 0)
	row.Position = UDim2.fromOffset(w - g.pad - g.close - g.closeGap, g.tab.top)
	row.AutomaticSize = Enum.AutomaticSize.X
	row.Size = UDim2.fromOffset(0, g.tab.h)
	local rowList = Instance.new("UIListLayout")
	rowList.FillDirection = Enum.FillDirection.Horizontal
	rowList.SortOrder = Enum.SortOrder.LayoutOrder
	rowList.VerticalAlignment = Enum.VerticalAlignment.Center
	rowList.Padding = UDim.new(0, g.tab.gap)
	rowList.Parent = row

	-- The header rule and its star.
	local rule = Core.rule(root, "Rule", 1.5, g.marker, g.markerGap, 2)
	rule.root.AnchorPoint = Vector2.new(0, 0.5)
	rule.root.Position = UDim2.fromOffset(g.pad, g.lineY)
	local ruleWidth = w - 2 * g.pad
	rule.layout(ruleWidth, 0.5)
	local markerAt = Instance.new("NumberValue")
	markerAt.Value = 0.5
	markerAt.Changed:Connect(function(v: number)
		rule.layout(ruleWidth, v)
	end)

	local content = Core.frame(root, "Content", 3)
	content.Position = UDim2.fromOffset(g.pad, g.contentTop)
	content.Size = UDim2.fromOffset(w - 2 * g.pad, h - g.contentTop - g.contentBottom)

	local tabs: { TabView } = {}
	local keyBadges: { Frame } = {}
	local chosen: TabView? = nil
	local tabListeners: { (string) -> () } = {}
	local keyMode = "none"

	local function paintTab(t: TabView)
		local on = chosen == t
		local lit = on or t.hover
		t.fill.ImageColor3 = if on then C.gold else C.silver
		t.fill.ImageTransparency = 1 - (if on then TAB_FILL.chosen elseif t.hover then TAB_FILL.idle else 0)
		t.rim.ImageColor3 = if on then C.goldRim else C.silver
		t.rim.ImageTransparency = if lit then Core.rimTransparency(if on then TAB_RIM.chosen else TAB_RIM.idle, g.controlRadius / plateArt.big, 1) else 1
		t.glow.Visible = on
		t.runner.Visible = on
		local colour = if on then C.gold elseif t.hover then C.silverHi else C.toneLight
		t.icon.ImageColor3 = colour
		local label = t.label
		if label then
			label.TextColor3 = colour
		end
	end

	local function tabCentre(t: TabView): number
		local rowRight = w - g.pad - g.close - g.closeGap
		local index = table.find(tabs, t) or 1
		local keyRoom = if keyMode ~= "none" and g.keys then g.keys.gap + (if keyMode == "gamepad" then g.keys.gamepad else g.keys.keyboard) else 0
		local fromRight = keyRoom + (#tabs - index) * (g.tab.w + g.tab.gap) + g.tab.w / 2
		return rowRight - fromRight
	end

	local function moveMarker(animate: boolean)
		local t = chosen
		if t == nil then
			return
		end
		local at = math.clamp((tabCentre(t) - g.pad) / ruleWidth, 0, 1)
		if animate then
			Core.tween(markerAt, Core.SLIDE, { Value = at })
		else
			markerAt.Value = at
		end
	end

	local function makeKeys()
		for _, badge in keyBadges do
			badge:Destroy()
		end
		table.clear(keyBadges)
		local keys = g.keys
		if keys == nil or keyMode == "none" then
			return
		end
		local labels = if keyMode == "gamepad" then { "LB", "RB" } else { "Q", "E" }
		for i, text in labels do
			local holder = Core.frame(row, "Key" .. text, 3)
			holder.LayoutOrder = if i == 1 then -1 else 10000
			local width = if keyMode == "gamepad" then keys.gamepad else keys.keyboard
			holder.Size = UDim2.fromOffset(width + keys.gap, g.tab.h)
			local badge = Core.keyBadge(holder, text, keys.h, keys.text, 4)
			badge.AnchorPoint = Vector2.new(if i == 1 then 0 else 1, 0.5)
			badge.Position = UDim2.fromScale(if i == 1 then 0 else 1, 0.5)
			badge.Size = UDim2.fromOffset(width, keys.h)
			table.insert(keyBadges, holder)
		end
	end

	local function setTabs(list: { Tab })
		for _, t in tabs do
			t.button:Destroy()
		end
		table.clear(tabs)
		chosen = nil
		for i, spec in list do
			local b = Instance.new("TextButton")
			b.Name = spec.id
			b.Text = ""
			b.AutoButtonColor = false
			b.BackgroundTransparency = 1
			b.LayoutOrder = i
			b.Size = UDim2.fromOffset(g.tab.w, g.tab.h)
			b.ZIndex = 3
			b.Parent = row
			local glow = Core.slice(b, plateArt, "glow", g.controlRadius, C.gold, 1 - TAB_GLOW, 3)
			local fill = Core.slice(b, plateArt, "fill", g.controlRadius, C.silver, 1, 3)
			local rim = Core.slice(b, plateArt, "rim", g.controlRadius, C.silver, 1, 3)
			local runner = Core.slice(b, plateArt, "rim", g.controlRadius, C.goldHi, 0, 4)
			runner.Name = "Runner"
			local runnerGradient = Core.gradient(
				runner,
				nil,
				NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.14, 1),
					NumberSequenceKeypoint.new(1, 1),
				}),
				0
			)
			local iconY = if g.labels then (g.tab.h - (g.icon + LABEL_GAP + g.labelSize)) / 2 + g.icon / 2 else g.tab.h / 2
			local icon = Core.icon(b, spec.icon, g.icon, C.toneLight, 5)
			icon.Position = UDim2.new(0.5, 0, 0, iconY)
			local label: TextLabel? = nil
			if g.labels then
				local t = Core.text(b, "Label", { font = F.display, size = g.labelSize, colour = C.toneLight, tracking = 0.06, caps = true, z = 5 })
				t.label.AnchorPoint = Vector2.new(0.5, 0)
				t.label.Position = UDim2.new(0.5, 0, 0, iconY + g.icon / 2 + LABEL_GAP)
				t.label.Size = UDim2.fromOffset(g.tab.w + 12, g.labelSize)
				t.set(spec.title)
				label = t.label
			end
			local view: TabView = {
				id = spec.id,
				title = spec.title,
				button = b,
				fill = fill,
				rim = rim,
				glow = glow,
				runner = runner,
				runnerGradient = runnerGradient,
				icon = icon,
				label = label,
				hover = false,
			}
			Core.pressable(b, 1.04, 0.98, function(on)
				view.hover = on
				paintTab(view)
			end)
			b.Activated:Connect(function()
				for _, fn in tabListeners do
					fn(spec.id)
				end
			end)
			paintTab(view)
			table.insert(tabs, view)
		end
		makeKeys()
	end

	local function select(id: string, animate: boolean)
		local found: TabView? = nil
		for _, t in tabs do
			if t.id == id then
				found = t
			end
		end
		if found == nil then
			error(`Glass.Window: no tab '{id}'`, 2)
		end
		local previous = chosen
		chosen = found
		if previous then
			paintTab(previous)
		end
		paintTab(found)
		title.set(found.title)
		moveMarker(animate)
		if animate and previous ~= found then
			local ring = Core.slice(found.button, plateArt, "rim", g.controlRadius + 2, C.goldRim, 0.1, 6, -2)
			local scale = Instance.new("UIScale")
			scale.Parent = ring
			local info = TweenInfo.new(Core.T.selRing, Enum.EasingStyle.Cubic)
			Core.tween(ring, info, { ImageTransparency = 1 })
			Core.tween(scale, info, { Scale = 1.16 })
			task.delay(info.Time, function()
				ring:Destroy()
			end)
		end
	end

	local function setKeys(mode: string)
		assert(mode == "keyboard" or mode == "gamepad" or mode == "none", `Glass.Window: no key mode '{mode}'`)
		keyMode = mode
		closeBadge.Visible = mode == "gamepad"
		makeKeys()
		moveMarker(false)
	end

	local function step(now: number)
		local t = chosen
		if t == nil then
			return
		end
		local breath = BREATH_LOW + (BREATH_HIGH - BREATH_LOW) * (0.5 + 0.5 * math.sin(now * math.pi / BREATH_SECONDS))
		t.glow.ImageTransparency = 1 - TAB_GLOW * breath
		t.runnerGradient.Rotation = (now / RUNNER_SECONDS * 360) % 360
	end

	return {
		root = root,
		content = content,
		close = close,
		setTabs = setTabs,
		select = select,
		onTab = function(fn: (string) -> ())
			table.insert(tabListeners, fn)
		end,
		setKeys = setKeys,
		step = step,
	}
end

return Window
