--!strict
--[[
	ToolWheel: every tool round the screen's middle, as on the "HUD, the
	remaining pieces" canvas. Holding the tool input opens it
	(ToolController); the pointer (the mouse, a finger still on the tool
	slot, the right stick) picks one, lit gold, its name and what it does on
	the round plate in the middle; letting go takes it out. Tools keep their
	place whether owned or not; ones not owned are dim and can't be picked.

	  wheel.open(tools, pointed)   tools: Entry list, clockwise from the top
	  wheel.update()               each frame while open: follows the pointer
	  wheel.close() -> string?     the pointed tool's key, if owned
	  wheel.isOpen()

	A private part of Hud (Hud.toolWheel).
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(UiFolder.Keys)
local Kit = require(script.Parent.Kit)

local ToolWheel = {}

local C = Core.C
local F = Core.F

local BACKDROP_ALPHA = 0.42
local TILE_RADIUS_SHARE = 16 / 68 -- a hotbar slot's big corners for its size
local TILE_EDGE = 4
local HUB_EDGE = 5
local HUB_GAP_SHARE = 0.05
local HUB_TEXT_SHARE = 0.8 -- the hub's words wrap within this much of it
local NAME_TRACKING = 0.06
local DULL_ICON = 0.68 -- a tool not owned: its icon's transparency
local COUNT_INSET = Vector2.new(7, 5) -- at a 76 px tile
local COUNT_TILE = 76
local CARET_SHARE = 0.09
local CARET_OUT = 0.06 -- past the hub's edge, for its size
local HINT_DROP = 18 -- below the bottom tile
local HINT_HEIGHT = 40
local STICK_DEAD = 0.5
local TOUCH_TYPES = { [Enum.UserInputType.Touch] = true }

export type Entry = { key: string, name: string, icon: string, blurb: string, count: number, owned: boolean }
export type Wheel = {
	open: (tools: { Entry }, pointed: number?) -> (),
	update: () -> (),
	close: () -> string?,
	isOpen: () -> boolean,
	setMode: (mode: Keys.Mode) -> (),
}

type Tile = { plate: Core.Plate, icon: ImageLabel, count: Core.Text }

-- Which of n places, clockwise from the top, a direction points at.
local function placeOf(direction: Vector2, n: number): number
	local angle = math.deg(math.atan2(direction.X, -direction.Y)) % 360
	local step = 360 / n
	return math.floor((angle + step / 2) / step) % n + 1
end

function ToolWheel.new(gui: Instance, layout: HudLayout.Layout, actionName: string): Wheel
	local w = layout.wheel
	local texts = layout.text
	local root = Core.frame(gui, "ToolWheel", 10)
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false
	local backdrop = Core.frame(root, "Backdrop", 1)
	backdrop.BackgroundColor3 = C.night
	backdrop.BackgroundTransparency = 1 - BACKDROP_ALPHA
	backdrop.Size = UDim2.fromScale(1, 1)
	-- A Modal button frees the mouse in first person so the wheel can be pointed at; a pixel
	-- of one, so a finger held on the tool slot isn't taken from it.
	local freeMouse = Instance.new("TextButton")
	freeMouse.Name = "FreeMouse"
	freeMouse.Text = ""
	freeMouse.BackgroundTransparency = 1
	freeMouse.Size = UDim2.fromOffset(1, 1)
	freeMouse.Modal = true
	freeMouse.Parent = root
	local group = HudLayout.group(root, layout.anchors.middle, layout)
	group.Name = "Wheel"
	group.ZIndex = 2

	local hub = Core.plate(group, "Hub", { radius = w.hub / 2, edge = HUB_EDGE, round = true, z = 3 })
	Core.place(hub.root, w.x - w.hub / 2, w.y - w.hub / 2, w.hub, w.hub)
	local column = Core.frame(hub.root, "Words", 4)
	column.AnchorPoint = Vector2.new(0.5, 0.5)
	column.Position = UDim2.fromScale(0.5, 0.5)
	column.Size = UDim2.fromOffset(w.hub * HUB_TEXT_SHARE, w.hub * HUB_TEXT_SHARE)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, math.round(w.hub * HUB_GAP_SHARE))
	list.Parent = column
	local hubIcon = Kit.rowIcon(column, "tool", w.hubIcon, C.gold, 1, 4)
	local name = Core.text(column, "Name", { font = F.display, size = texts.wheelName, colour = C.silverHi, tracking = NAME_TRACKING, z = 4 })
	name.label.Size = UDim2.new(1, 0, 0, texts.wheelName)
	name.label.LayoutOrder = 2
	local blurb = Core.text(column, "Blurb", { font = F.body, size = texts.wheelBlurb, colour = C.toneLight, z = 4 })
	blurb.label.Size = UDim2.new(1, 0, 0, texts.wheelBlurb)
	blurb.label.AutomaticSize = Enum.AutomaticSize.Y
	blurb.label.TextWrapped = true
	blurb.label.LayoutOrder = 3

	local caretSize = math.round(w.hub * CARET_SHARE)
	local caret = Core.icon(group, "arrow", caretSize, C.gold, 4)

	local hint = Kit.hints(group, "Hint", HINT_HEIGHT, texts.hint, 3)
	hint.root.AnchorPoint = Vector2.new(0.5, 0)
	hint.root.Position = UDim2.fromOffset(w.x, w.y + w.radius + w.tile / 2 + HINT_DROP)
	local caps = Keys.forAction(actionName)
	local function setMode(mode: Keys.Mode)
		local key = Keys.pick(caps, mode)
		hint.set(if key then { { key = key, words = "Let go to take it out" } } else {})
	end
	setMode(Keys.mode())

	local tiles: { Tile } = {}
	local entries: { Entry } = {}
	local pointed = 1
	local lastTouch: Vector2? = nil

	local function tileAt(i: number, n: number): Tile
		local tile = tiles[i]
		if tile == nil then
			local plate = Core.plate(group, `Tool{i}`, { radius = math.round(w.tile * TILE_RADIUS_SHARE), edge = TILE_EDGE, z = 3 })
			local icon = Core.icon(plate.root, "tool", w.icon, C.silverHi, 4)
			local count = Core.text(plate.root, "Count", {
				font = F.bold,
				size = texts.wheelCount,
				colour = C.white,
				shadow = 0.5,
				alignX = Enum.TextXAlignment.Right,
				z = 5,
			})
			local inset = COUNT_INSET * (w.tile / COUNT_TILE)
			count.label.AnchorPoint = Vector2.new(1, 1)
			count.label.Position = UDim2.new(1, -inset.X, 1, -inset.Y)
			count.label.Size = UDim2.fromOffset(w.tile, texts.wheelCount)
			tile = { plate = plate, icon = icon, count = count }
			tiles[i] = tile
		end
		local angle = math.rad((i - 1) * 360 / n)
		Core.place(tile.plate.root, w.x + w.radius * math.sin(angle) - w.tile / 2, w.y - w.radius * math.cos(angle) - w.tile / 2, w.tile, w.tile)
		return tile
	end

	local function paint()
		for i, entry in entries do
			local tile = tiles[i]
			local on = i == pointed
			tile.plate.setLook(if on and entry.owned then "selected" else "idle")
			tile.icon.ImageColor3 = if on and entry.owned then C.gold else C.silverHi
		end
		local entry = entries[pointed]
		if entry == nil then
			return
		end
		Core.setIcon(hubIcon, entry.icon)
		hubIcon.ImageTransparency = if entry.owned then 0 else DULL_ICON
		name.set(entry.name)
		blurb.set(if entry.owned then entry.blurb else `{entry.blurb} · not owned`)
		local angle = math.rad((pointed - 1) * 360 / #entries)
		local reach = w.hub / 2 + w.hub * CARET_OUT
		caret.Position = UDim2.fromOffset(w.x + reach * math.sin(angle), w.y - reach * math.cos(angle))
		caret.Rotation = math.deg(angle)
	end

	-- Where the player points, from the hub's centre in screen pixels; nil: not pointing.
	local function pointer(): Vector2?
		local input = UserInputService.PreferredInput
		local centre = hub.root.AbsolutePosition + hub.root.AbsoluteSize / 2
		local deadZone = hub.root.AbsoluteSize.X / 2
		if input == Enum.PreferredInput.Gamepad then
			for _, state in UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1) do
				if state.KeyCode == Enum.KeyCode.Thumbstick2 then
					local stick = Vector2.new(state.Position.X, -state.Position.Y)
					return if stick.Magnitude >= STICK_DEAD then stick else nil
				end
			end
			return nil
		end
		local at = if input == Enum.PreferredInput.Touch then lastTouch else UserInputService:GetMouseLocation()
		if at == nil then
			return nil
		end
		local offset = at - centre
		return if offset.Magnitude >= deadZone then offset else nil
	end

	-- A touch's spot is under the top bar's inset; the HUD's screen ignores it.
	UserInputService.InputChanged:Connect(function(input: InputObject)
		if root.Visible and TOUCH_TYPES[input.UserInputType] then
			local inset = GuiService:GetGuiInset()
			lastTouch = Vector2.new(input.Position.X, input.Position.Y) + inset
		end
	end)

	return {
		open = function(tools: { Entry }, start: number?)
			entries = tools
			for i = 1, #tools do
				local tile = tileAt(i, #tools)
				local entry = tools[i]
				tile.plate.root.Visible = true
				Core.setIcon(tile.icon, entry.icon)
				tile.icon.ImageTransparency = if entry.owned then 0 else DULL_ICON
				tile.count.set(if entry.count > 1 then `×{entry.count}` else "")
			end
			for i = #tools + 1, #tiles do
				tiles[i].plate.root.Visible = false
			end
			pointed = math.clamp(start or 1, 1, math.max(1, #tools))
			lastTouch = nil
			freeMouse.Visible = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
			root.Visible = #tools > 0
			paint()
		end,
		update = function()
			if not root.Visible then
				return
			end
			local direction = pointer()
			if direction then
				local place = placeOf(direction, #entries)
				if place ~= pointed then
					pointed = place
					paint()
				end
			end
		end,
		close = function(): string?
			if not root.Visible then
				return nil
			end
			root.Visible = false
			local entry = entries[pointed]
			return if entry and entry.owned then entry.key else nil
		end,
		isOpen = function(): boolean
			return root.Visible
		end,
		setMode = setMode,
	}
end

return ToolWheel
