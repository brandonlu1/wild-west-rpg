--!strict
--[[
	Chart: the Map page's window onto the territory. The painted picture with
	the land's names, a pin for each found place, the player's arrow, the
	dashed line to the waypoint, the Dead Man's Zone once found, and over it
	the waypoint banner, north, the scale and the zoom buttons. Drag to pan.
	A private part of MapController; the sums are Shared/Progression/MapView.

	  Chart.new(parent, layout, actions) -> chart
	  chart.open(fx, fz)            back to the opening zoom, centred there
	  chart.centre(fx, fz)
	  chart.show(state, selected?)  the found places and the waypoint
	  chart.player(x?, z?, bearing) every frame; nil while there's no character
	  chart.banner(words?)          the waypoint's distance and heading
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local MapView = require(ReplicatedStorage.Shared.Progression.MapView)
local Places = require(ReplicatedStorage.Shared.Tables.Places)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local MapArt = require(script:FindFirstAncestor("Client").Ui.MapArt)
local Kinds = require(script.Parent.Kinds)
local Layouts = require(script.Parent.Layout)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local DRAG_SLOP = 6 -- px a press may wander and still count as a tap
local MOVED_STUDS = 0.5 -- less than this leaves the arrow and the line where they are
local TURNED_DEGREES = 1
local PIN_BUTTON, PIN_DOT, PIN_ICON = 44, 34, 19
local PIN_SELECTED_SCALE = 1.16
local ARROW_DISC, ARROW_ICON = 30, 21
local TRAIL_ON, TRAIL_OFF, TRAIL_WIDTH, TRAIL_EDGE = 11, 8, 4, 2
local TILE_OVERLAP = 1 -- px, so no seam shows between tiles
local NAME_WIDTH = 0.8 -- em per letter, a generous guess for a tracked capital
local DARK = Color3.fromRGB(19, 21, 27)
local PAPER = Color3.fromHex("fdf8ea")
local NAME_INK = Color3.fromHex("221a16")
local TRAIL_INK = Color3.fromHex("241808")
local ARROW_INK = Color3.fromHex("3a2805")

-- Names of land and water: where each sits on the picture (fraction) and its slant.
local LAND_NAMES = {
	{ text = "Silver Lake", fx = 0.175, fz = 0.166, angle = 0 },
	{ text = "Sweetwater", fx = 0.374, fz = 0.47, angle = 88 },
	{ text = "Red Fork", fx = 0.110, fz = 0.47, angle = 83 },
	{ text = "Rio Lazaro", fx = 0.787, fz = 0.556, angle = -74 },
	{ text = "Starfall Crater", fx = 0.585, fz = 0.424, angle = 0 },
}
-- Which side of its pin each name sits on, picked so neighbours don't collide.
local TAG_SIDES: { [string]: string } = {
	Dustwater = "above",
	CoyoteRange = "left",
	ScorpionFlats = "above",
	RattlebarrelsLair = "below",
	HollowMesa = "left",
	SaguaroBurrows = "below",
	TimberlinePines = "below",
	JudgesWaterHole = "below",
	Hoodoos = "below",
}
local TAG_AT: { [string]: { anchor: Vector2, offset: Vector2 } } = {
	right = { anchor = Vector2.new(0, 0.5), offset = Vector2.new(20, 0) },
	left = { anchor = Vector2.new(1, 0.5), offset = Vector2.new(-20, 0) },
	above = { anchor = Vector2.new(0.5, 1), offset = Vector2.new(0, -19) },
	below = { anchor = Vector2.new(0.5, 0), offset = Vector2.new(0, 19) },
}

export type Actions = { pick: (place: Places.Place) -> (), clearWaypoint: () -> () }

export type Chart = {
	open: (fx: number, fz: number) -> (),
	centre: (fx: number, fz: number) -> (),
	show: (state: MapView.State?, selected: Places.Place?) -> (),
	player: (x: number?, z: number?, bearing: number) -> (),
	banner: (words: string?) -> (),
}

type Pin = {
	button: TextButton,
	dot: Frame,
	ring: UIStroke,
	grow: UIScale,
	flag: Frame,
	tag: TextButton,
	tagRing: UIStroke,
}

local Chart = {}

local function circle(parent: Instance, name: string, size: number, colour: Color3, transparency: number, z: number?): Frame
	local disc = Core.frame(parent, name, z)
	disc.AnchorPoint = Vector2.new(0.5, 0.5)
	disc.Position = UDim2.fromScale(0.5, 0.5)
	disc.Size = UDim2.fromOffset(size, size)
	disc.BackgroundColor3 = colour
	disc.BackgroundTransparency = transparency
	Core.corner(disc)
	return disc
end

local function panel(parent: Instance, name: string, z: number): Frame
	local f = Core.frame(parent, name, z)
	f.BackgroundColor3 = DARK
	f.BackgroundTransparency = 0.08
	Core.corner(f, UDim.new(0, 9))
	return f
end

local function padding(parent: Instance, left: number, right: number, top: number, bottom: number)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, left)
	pad.PaddingRight = UDim.new(0, right)
	pad.PaddingTop = UDim.new(0, top)
	pad.PaddingBottom = UDim.new(0, bottom)
	pad.Parent = parent
end

local function row(parent: Instance, gap: number, direction: Enum.FillDirection, align: Enum.VerticalAlignment?)
	local list = Instance.new("UIListLayout")
	list.FillDirection = direction
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, gap)
	list.VerticalAlignment = align or Enum.VerticalAlignment.Center
	list.Parent = parent
end

function Chart.new(parent: Instance, layout: Layouts.Layout, actions: Actions): Chart
	local spec = layout.chart
	local phone = layout.phone

	local zoom = spec.start
	local cx, cy = 0.5, 0.5
	local view = MapView.view(spec.sizes[zoom], spec.w, spec.h, cx, cy)
	local state: MapView.State? = nil
	local selected: Places.Place? = nil
	local standing: Vector2? = nil -- the player's (x, z)
	local facing = 0

	local root = Core.frame(parent, "Chart", 2)
	root.Size = UDim2.fromOffset(spec.w, spec.h)
	root.BackgroundColor3 = Color3.fromHex("15171c")
	root.BackgroundTransparency = 0
	root.ClipsDescendants = true
	Core.corner(root, UDim.new(0, 6))

	local catcher = Instance.new("TextButton")
	catcher.Name = "Drag"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Size = UDim2.fromScale(1, 1)
	catcher.ZIndex = 1
	catcher.Parent = root

	-- The picture and the pins move together; the trail, drawn in window px, goes between them.
	local ground = Core.frame(root, "Ground", 2)
	local trail = Core.frame(root, "Trail", 3)
	trail.Size = UDim2.fromScale(1, 1)
	local marks = Core.frame(root, "Marks", 4)

	---------------------------------------------------------------- picture

	local across = MapArt.tilesAcross
	for i, image in MapArt.tiles do
		local column, line = (i - 1) % across, math.floor((i - 1) / across)
		local tile = Core.image(ground, "Tile" .. i, 1)
		tile.Image = image
		tile.Position = UDim2.fromScale(column / across, line / across)
		tile.Size = UDim2.new(1 / across, TILE_OVERLAP, 1 / across, TILE_OVERLAP)
	end

	local zone = Core.image(ground, "DeadMansZone", 2)
	local west, north = MapView.fraction(MapArt.zone.x0, MapArt.zone.z0)
	local east, south = MapView.fraction(MapArt.zone.x1, MapArt.zone.z1)
	zone.Image = MapArt.zone.image
	zone.Position = UDim2.fromScale(west, north)
	zone.Size = UDim2.fromScale(east - west, south - north)
	zone.Visible = false

	local names: { { label: TextLabel, fx: number, fz: number, w: number, h: number, angle: number } } = {}
	for _, land in LAND_NAMES do
		local name = Core.text(ground, land.text, { font = F.display, size = spec.land, colour = PAPER, tracking = 0.14, caps = true, z = 3 })
		local w, h = #land.text * spec.land * NAME_WIDTH, spec.land * 1.4
		name.label.AnchorPoint = Vector2.new(0.5, 0.5)
		name.label.Position = UDim2.fromScale(land.fx, land.fz)
		name.label.Size = UDim2.fromOffset(w, h)
		name.label.Rotation = land.angle
		local ink = Core.stroke(name.label, NAME_INK, 1.5, 0.15)
		ink.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		name.set(land.text)
		table.insert(names, { label = name.label, fx = land.fx, fz = land.fz, w = w, h = h, angle = land.angle })
	end

	---------------------------------------------------------------- drag

	local press: { input: InputObject, at: Vector3, cx: number, cy: number }? = nil
	local dragged = false
	local arrange: () -> ()

	local function pressed(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			press = { input = input, at = input.Position, cx = view.cx, cy = view.cy }
			dragged = false
		end
	end
	catcher.InputBegan:Connect(pressed)

	UserInputService.InputChanged:Connect(function(input)
		local held = press
		if held == nil then
			return
		end
		local mouse = input.UserInputType == Enum.UserInputType.MouseMovement
			and held.input.UserInputType == Enum.UserInputType.MouseButton1
		if not mouse and input ~= held.input then
			return
		end
		-- the menu is scaled to the screen: screen px back into the window's own
		local scale = root.AbsoluteSize.X / spec.w
		local dx, dy = (input.Position.X - held.at.X) / scale, (input.Position.Y - held.at.Y) / scale
		if not dragged and math.sqrt(dx * dx + dy * dy) < DRAG_SLOP then
			return
		end
		dragged = true
		cx, cy = held.cx - dx / view.size, held.cy - dy / view.size
		arrange()
	end)
	UserInputService.InputEnded:Connect(function(input)
		local held = press
		if held and input.UserInputType == held.input.UserInputType then
			press = nil
		end
	end)

	---------------------------------------------------------------- pins

	local function buildPin(place: Places.Place): Pin
		local look = Kinds[place.kind]
		assert(look, `Chart: no look for a '{place.kind}'`)
		local button = Instance.new("TextButton")
		button.Name = place.id
		button.Text = ""
		button.AutoButtonColor = false
		button.BackgroundTransparency = 1
		button.AnchorPoint = Vector2.new(0.5, 0.5)
		button.Position = UDim2.fromScale(MapView.fraction(place.x, place.z))
		button.Size = UDim2.fromOffset(PIN_BUTTON, PIN_BUTTON)
		button.ZIndex = 1
		button.Visible = false
		button.Parent = marks

		local dot = circle(button, "Dot", PIN_DOT, DARK, 0, 1) -- solid, so the trail stops at it
		local ring = Core.stroke(dot, look.colour, 2, 0)
		local grow = Instance.new("UIScale")
		grow.Parent = dot
		Core.icon(dot, look.icon, PIN_ICON, look.colour, 2)

		local flag = circle(button, "Flag", 22, C.gold, 0, 2)
		flag.Position = UDim2.new(1, -4, 0, 5)
		Core.icon(flag, "flag", 13, ARROW_INK, 2)

		local side = TAG_AT[TAG_SIDES[place.id] or "right"]
		local tag = Instance.new("TextButton")
		tag.Name = "Name"
		tag.AutoButtonColor = false
		tag.BorderSizePixel = 0
		tag.BackgroundColor3 = DARK
		tag.BackgroundTransparency = 0.18
		tag.FontFace = F.semibold
		tag.TextSize = spec.tag
		tag.TextColor3 = C.text
		tag.Text = place.name
		tag.AnchorPoint = side.anchor
		tag.Position = UDim2.new(0.5, side.offset.X, 0.5, side.offset.Y)
		tag.AutomaticSize = Enum.AutomaticSize.XY
		tag.Size = UDim2.new()
		tag.ZIndex = 3
		tag.Parent = button
		padding(tag, if phone then 6 else 8, if phone then 6 else 8, if phone then 2 else 3, if phone then 2 else 3)
		Core.corner(tag, UDim.new(0, 6))
		local tagRing = Core.stroke(tag, C.gold, 1, 1)

		Core.pressable(button, 1.08, 0.96)
		local function pick()
			if not dragged then
				actions.pick(place)
			end
		end
		for _, part in { button, tag } do
			part.InputBegan:Connect(pressed) -- a drag may start on a pin
			part.Activated:Connect(pick)
		end
		return { button = button, dot = dot, ring = ring, grow = grow, flag = flag, tag = tag, tagRing = tagRing }
	end

	local pins: { [string]: Pin } = {}
	for _, place in Places.list do
		pins[place.id] = buildPin(place)
	end

	local me = circle(marks, "You", ARROW_DISC, C.white, 0.72, 5)
	Core.stroke(me, C.white, 2, 0)
	local arrowEdge = Core.icon(me, "arrow", ARROW_ICON + 5, ARROW_INK, 1)
	local arrow = Core.icon(me, "arrow", ARROW_ICON, C.gold, 2)
	me.Visible = false

	---------------------------------------------------------------- trail

	local strokes: { { edge: Frame, line: Frame } } = {}

	local function stroke(i: number): { edge: Frame, line: Frame }
		local pair = strokes[i]
		if pair == nil then
			local edge = Core.frame(trail, "Edge", 1)
			edge.AnchorPoint = Vector2.new(0.5, 0.5)
			edge.BackgroundColor3 = TRAIL_INK
			edge.BackgroundTransparency = 0.15
			local line = Core.frame(trail, "Dash", 2)
			line.AnchorPoint = Vector2.new(0.5, 0.5)
			line.BackgroundColor3 = Color3.fromHex("ffd45c")
			line.BackgroundTransparency = 0
			pair = { edge = edge, line = line }
			strokes[i] = pair
		end
		return pair
	end

	local function drawTrail()
		local dashes: { MapView.Dash } = {}
		local target = state and state.pinned
		local from = standing
		if target and from then
			local x1, y1 = MapView.project(view, MapView.fraction(from.X, from.Y))
			local x2, y2 = MapView.project(view, MapView.fraction(target.x, target.z))
			dashes = MapView.dashes(x1, y1, x2, y2, TRAIL_ON, TRAIL_OFF, spec.w, spec.h)
		end
		for i, dash in dashes do
			local pair = stroke(i)
			for _, part in { { pair.edge, dash.length + TRAIL_EDGE, TRAIL_WIDTH + 2 * TRAIL_EDGE }, { pair.line, dash.length, TRAIL_WIDTH } } do
				local frame = part[1] :: Frame
				frame.Position = UDim2.fromOffset(dash.x, dash.y)
				frame.Size = UDim2.fromOffset(part[2] :: number, part[3] :: number)
				frame.Rotation = dash.angle
				frame.Visible = true
			end
		end
		for i = #dashes + 1, #strokes do
			strokes[i].edge.Visible = false
			strokes[i].line.Visible = false
		end
	end

	---------------------------------------------------------------- overlays

	local banner = panel(root, "Waypoint", 10)
	banner.Active = true -- it takes the presses over it, not the map under it
	banner.AutomaticSize = Enum.AutomaticSize.X
	banner.Size = UDim2.fromOffset(0, if phone then 46 else 56)
	banner.AnchorPoint = if phone then Vector2.new(0, 1) else Vector2.new(0, 0)
	banner.Position = if phone then UDim2.new(0, spec.inset, 1, -spec.inset) else UDim2.fromOffset(spec.inset, spec.inset)
	banner.Visible = false
	Core.stroke(banner, C.goldRim, 1, 0.38)
	padding(banner, if phone then 9 else 14, if phone then 1 else 6, 0, 0)
	row(banner, if phone then 6 else 10, Enum.FillDirection.Horizontal)

	local mark = Core.frame(banner, "Mark", 1)
	mark.LayoutOrder = 1
	mark.Size = UDim2.fromOffset(if phone then 15 else 20, if phone then 15 else 20)
	Core.icon(mark, "flag", if phone then 15 else 20, C.gold, 2)

	local words = Core.frame(banner, "Words", 1)
	words.LayoutOrder = 2
	words.AutomaticSize = Enum.AutomaticSize.XY
	words.Size = UDim2.new()
	row(words, if phone then 0 else 10, if phone then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal)

	local function word(order: number, font: Font, size: number, colour: Color3): Core.Text
		local text = Core.text(words, "Word" .. order, { font = font, size = size, colour = colour, alignX = Enum.TextXAlignment.Left, z = 2 })
		text.label.LayoutOrder = order
		text.label.AutomaticSize = Enum.AutomaticSize.X
		text.label.Size = UDim2.fromOffset(0, size + 3)
		return text
	end
	if not phone then
		word(1, F.display, 13, C.toneLight).set("WAYPOINT")
	end
	local bannerName = word(2, F.bold, if phone then 13 else 16, C.goldRim)
	local bannerFar = word(3, F.body, if phone then 11 else 14, C.body)

	local clear = Glass.button(banner, if phone then "×" else "CLEAR", "secondary", Vector2.new(if phone then 44 else 84, 44), 3)
	if phone then
		clear.label.TextSize = 22
	end
	clear.button.Activated:Connect(actions.clearWaypoint)

	local northDisc = circle(root, "North", spec.north, DARK, 0.15, 10)
	northDisc.Position = UDim2.new(1, -spec.inset - spec.north / 2, 0, spec.inset + spec.north / 2)
	local needle = Core.text(northDisc, "Needle", { font = F.bold, size = if phone then 10 else 12, colour = C.gold, z = 2 })
	needle.label.Size = UDim2.fromScale(1, 0.5)
	needle.label.Position = UDim2.fromScale(0, 0.04)
	needle.set("▲")
	local letter = Core.text(northDisc, "Letter", { font = F.display, size = if phone then 11 else 14, colour = C.white, z = 2 })
	letter.label.Size = UDim2.fromScale(1, 0.5)
	letter.label.Position = UDim2.fromScale(0, 0.44)
	letter.set("N")

	local scalePill = panel(root, "Scale", 10)
	scalePill.AnchorPoint = Vector2.new(0, 1)
	scalePill.Position = UDim2.new(0, spec.inset, 1, -spec.inset)
	scalePill.AutomaticSize = Enum.AutomaticSize.X
	scalePill.Size = UDim2.fromOffset(0, 28)
	scalePill.Visible = spec.scale
	padding(scalePill, 10, 10, 0, 0)
	row(scalePill, 8, Enum.FillDirection.Horizontal)
	local bar = Core.frame(scalePill, "Bar", 1)
	bar.LayoutOrder = 1
	for name, at in { Base = UDim2.fromScale(0, 1), Left = UDim2.fromScale(0, 0), Right = UDim2.fromScale(1, 0) } do
		local tick = Core.frame(bar, name, 1)
		tick.BackgroundColor3 = C.text
		tick.BackgroundTransparency = 0
		if name == "Base" then
			tick.AnchorPoint = Vector2.new(0, 1)
			tick.Size = UDim2.new(1, 0, 0, 2)
		else
			tick.AnchorPoint = Vector2.new(if name == "Right" then 1 else 0, 0)
			tick.Size = UDim2.new(0, 2, 1, 0)
		end
		tick.Position = at
	end
	local barWords = Core.text(scalePill, "Words", { font = F.semibold, size = 13, colour = C.text, z = 1 })
	barWords.label.LayoutOrder = 2
	barWords.label.AutomaticSize = Enum.AutomaticSize.X
	barWords.label.Size = UDim2.fromOffset(0, 18)

	local function zoomButton(name: string, icon: string, place: number, run: () -> ()): (TextButton, ImageLabel)
		local plate = Core.plate(root, name, { radius = 10, glass = 0.86, glow = false, button = true, z = 10 })
		local button = plate.root :: TextButton
		button.AnchorPoint = Vector2.new(1, 1)
		button.Position = UDim2.new(1, -spec.inset, 1, -spec.inset - place * (spec.control + spec.controlGap))
		button.Size = UDim2.fromOffset(spec.control, spec.control)
		local picture = Core.icon(button, icon, 20, C.silverHi, 2)
		Core.pressable(button)
		button.Activated:Connect(run)
		return button, picture
	end

	local zoomIn, zoomInIcon, zoomOut, zoomOutIcon

	local function zoomBy(step: number)
		local nextZoom = math.clamp(zoom + step, 1, #spec.sizes)
		if nextZoom ~= zoom then
			zoom = nextZoom
			cx, cy = view.cx, view.cy
			arrange()
		end
	end
	zoomIn, zoomInIcon = zoomButton("ZoomIn", "plus", 2, function()
		zoomBy(1)
	end)
	zoomOut, zoomOutIcon = zoomButton("ZoomOut", "minus", 1, function()
		zoomBy(-1)
	end)
	zoomButton("FindMe", "locate", 0, function()
		local at = standing
		if at then
			zoom = math.max(zoom, spec.start)
			cx, cy = MapView.fraction(at.X, at.Y)
			arrange()
		end
	end)

	local rim = Core.fill(root, "Rim", 20)
	Core.corner(rim, UDim.new(0, 6))
	Core.stroke(rim, C.silver, 1, 0.7)

	---------------------------------------------------------------- arranging

	local function placeArrow()
		local at = standing
		if at == nil then
			me.Visible = false
			return
		end
		local fx, fz = MapView.fraction(at.X, at.Y)
		local px, py = MapView.project(view, fx, fz)
		local half = ARROW_DISC / 2
		me.Position = UDim2.fromScale(fx, fz)
		arrow.Rotation, arrowEdge.Rotation = facing, facing
		-- turned pictures aren't clipped, so the arrow hides before it could leave the window
		me.Visible = px >= half and py >= half and px <= spec.w - half and py <= spec.h - half
	end

	local function tagPins()
		local whole = zoom < spec.start
		for id, pin in pins do
			local chosen = selected ~= nil and selected.id == id
			local pinned = state ~= nil and state.pinned ~= nil and state.pinned.id == id
			local lit = chosen or pinned
			pin.tag.Visible = lit or not whole
			pin.tag.TextColor3 = if lit then C.goldRim else C.text
			pin.tagRing.Transparency = if lit then 0.3 else 1
			pin.flag.Visible = pinned
			pin.grow.Scale = if chosen then PIN_SELECTED_SCALE else 1
			local place = Places.byId[id]
			pin.ring.Color = if chosen then C.goldRim else Kinds[place.kind].colour
			pin.ring.Thickness = if chosen then 3 else 2
			pin.button.ZIndex = if chosen then 3 elseif pinned then 2 else 1
		end
	end

	function arrange()
		view = MapView.view(spec.sizes[zoom], spec.w, spec.h, cx, cy)
		cx, cy = view.cx, view.cy
		local left, top = MapView.project(view, 0, 0)
		for _, layer in { ground, marks } do
			layer.Position = UDim2.fromOffset(left, top)
			layer.Size = UDim2.fromOffset(view.size, view.size)
		end
		for _, name in names do
			local px, py = MapView.project(view, name.fx, name.fz)
			name.label.Visible = MapView.rotatedFits(px, py, name.w, name.h, name.angle, spec.w, spec.h)
		end
		placeArrow()
		drawTrail()
		tagPins()

		local metres, px = MapView.scaleBar(view.size)
		bar.Size = UDim2.fromOffset(px, 8)
		barWords.set(if metres >= 1000 then `{metres / 1000} km` else `{metres} m`)
		for button, icon in { [zoomIn] = zoomInIcon, [zoomOut] = zoomOutIcon } do
			local can = if button == zoomIn then zoom < #spec.sizes else zoom > 1
			button.Interactable = can
			icon.ImageTransparency = if can then 0 else 0.6
		end
	end

	arrange()

	return {
		open = function(fx: number, fz: number)
			zoom, cx, cy = spec.start, fx, fz
			press = nil
			arrange()
		end,
		centre = function(fx: number, fz: number)
			cx, cy = fx, fz
			arrange()
		end,
		show = function(nextState: MapView.State?, nextSelected: Places.Place?)
			state, selected = nextState, nextSelected
			local found: { [string]: boolean } = {}
			for _, place in if state then state.places else {} do
				found[place.id] = true
			end
			for id, pin in pins do
				pin.button.Visible = found[id] == true
			end
			zone.Visible = found.DeadMansZone == true
			local pinned = state and state.pinned
			banner.Visible = pinned ~= nil
			bannerName.set(if pinned then pinned.name else "")
			drawTrail()
			tagPins()
		end,
		player = function(x: number?, z: number?, bearing: number)
			local before = standing
			local at = if x and z then Vector2.new(x, z) else nil
			local moved = (before == nil) ~= (at == nil) or (before ~= nil and at ~= nil and (at - before).Magnitude >= MOVED_STUDS)
			if not moved and math.abs(bearing - facing) < TURNED_DEGREES then
				return
			end
			standing, facing = at, bearing
			placeArrow()
			if moved then
				drawTrail()
			end
		end,
		banner = function(far: string?)
			bannerFar.set(far or "")
		end,
	}
end

return Chart
