--!strict
--[[
	Kit: what the HUD's parts share: number formats, icon names, the slot
	type, input buttons and the hover name tag. A private part of Hud.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Tokens = require(UiFolder.Tokens)

local Kit = {}

local C = Core.C
local F = Core.F

local SHORT_FROM = 100000 -- money from here on shows as 123K, 1.2M
local INPUT_WAIT = 30 -- seconds to wait for the server to build the player's inputs
-- Names the game uses for a picture the atlas has under another name.
local ICON_ALIASES = { pistol = "revolver", pistols = "revolver" }

local TAG_HEIGHT = 26
local TAG_TEXT = 13
local TAG_PAD = 10
local TAG_GAP = 10 -- px between the hovered thing and its tag

-- One hotbar slot or pad button, as Hud.slot returns it.
export type Slot = {
	button: GuiButton,
	setVisible: (on: boolean) -> (),
	setName: (name: string) -> (), -- the hover tag's words (pad buttons keep their own word)
	setIcon: (name: string?) -> (), -- a GlassArt icon; nil or a name it lacks shows the slot's own
	setRarity: (rarity: string?) -> (), -- shown with the name in the hover tag
	setLit: (on: boolean) -> (), -- in use: items gold, moves steel
	setCooldown: (left: number, total: number) -> (), -- seconds; 0 left is ready
	setCover: (on: boolean) -> (), -- dark under a red sun: off at high noon (the Brand)
}

export type Flow = { root: Frame, row: Frame, plate: Core.Plate }
export type FlowSpec = { height: number, radius: number, padLeft: number, padRight: number, gap: number, button: boolean? }

local FLOW_EDGE = 4

-- A HUD plate as wide as its row: the caller fills `row` (laid out left to
-- right, centred on the height) and places `root` by its AnchorPoint.
function Kit.flow(parent: Instance, name: string, spec: FlowSpec, z: number?): Flow
	local zz = z or 2
	local root = Core.frame(parent, name, zz)
	root.Size = UDim2.fromOffset(0, spec.height)
	local plate = Core.plate(root, "Plate", { radius = spec.radius, edge = FLOW_EDGE, button = spec.button, z = zz })
	plate.root.Size = UDim2.fromScale(1, 1)
	local row = Core.frame(root, "Row", zz + 1)
	row.AutomaticSize = Enum.AutomaticSize.X
	row.Size = UDim2.fromOffset(0, spec.height)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, spec.gap)
	list.Parent = row
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, spec.padLeft)
	pad.PaddingRight = UDim.new(0, spec.padRight)
	pad.Parent = row

	-- AutomaticSize counts every descendant and the plate's shadow reaches past its edge, so
	-- an auto-sized root grows without end: it takes the row's width instead (unscaled by
	-- the row's known height, as AbsoluteSize carries the UIScale).
	local function fit()
		local size = row.AbsoluteSize
		if size.Y > 0 then
			root.Size = UDim2.fromOffset(math.ceil(size.X * spec.height / size.Y), spec.height)
		end
	end
	row:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return { root = root, row = row, plate = plate }
end

-- An icon in a row laid out by a UIListLayout (which ignores an icon's own centring).
function Kit.rowIcon(row: Instance, name: string, size: number, colour: Color3, order: number, z: number?): ImageLabel
	local holder = Core.frame(row, name .. "Icon", z)
	holder.Size = UDim2.fromOffset(size, size)
	holder.LayoutOrder = order
	return Core.icon(holder, name, size, colour, z)
end

-- A thin upright line between words in a row: `share` of the row's height.
function Kit.rowRule(row: Instance, share: number, order: number, z: number?): Frame
	local rule = Core.frame(row, "Rule", z)
	rule.Size = UDim2.new(0, 1, share, 0)
	rule.BackgroundColor3 = C.silver
	rule.BackgroundTransparency = 1 - Kit.RULE_ALPHA
	rule.LayoutOrder = order
	return rule
end

-- A health tube's fill and the trail a hit leaves (yours and your mates').
Kit.HEALTH_FILL = Core.stops({ { 0, "ff8a7e" }, { 0.48, "e8524a" }, { 1, "b9302c" } })
Kit.HEALTH_TRAIL = Core.stops({ { 0, "fff7e2" }, { 1, "f4dca2" } })
Kit.GOLD_FILL = Core.stops({ { 0, "c9a24e" }, { 0.7, "f2d07c" }, { 1, "fff7de" } }) -- the XP line, a run's time
Kit.HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"

-- A quest line, as the tracked quest and a run's objective draw it: a tick box,
-- the words and a count on the right. Sizes are the canvas's for 14 px rows.
export type RowState = "now" | "next" | "done" | "carry"
export type TickRow = { root: Frame, set: (words: string, count: string?, state: RowState) -> () }

local TICK_BOX = 13
local TICK_GAP = 9
local TICK_RIM_ALPHA = 0.7
local TICK_CORNER = 3
local COUNT_ROOM = 44 -- kept right of the words for "10/10"
Kit.ROW_TEXT = Color3.fromHex("e6e8eb")
Kit.ROW_HEIGHT = 1.2 -- a row's height for its text size

-- The caller places root and sets its width; `k` scales the canvas's 14 px row.
function Kit.tickRow(parent: Instance, rowSize: number, k: number, z: number): TickRow
	local function px(n: number): number
		return math.round(n * k)
	end
	local row = Core.frame(parent, "Line", z)
	row.Size = UDim2.new(1, 0, 0, math.round(rowSize * Kit.ROW_HEIGHT))
	local boxSize = px(TICK_BOX)
	local tickBox = Core.frame(row, "Box", z)
	tickBox.AnchorPoint = Vector2.new(0, 0.5)
	tickBox.Position = UDim2.fromScale(0, 0.5)
	tickBox.Size = UDim2.fromOffset(boxSize, boxSize)
	Core.corner(tickBox, UDim.new(0, math.max(2, px(TICK_CORNER))))
	local boxRim = Core.stroke(tickBox, C.silver, 1.5, 1 - TICK_RIM_ALPHA)
	local tick = Core.icon(tickBox, "check", boxSize, C.gold, z + 1)
	local carry = Core.icon(row, "warn", boxSize, C.warn, z)
	carry.Position = UDim2.new(0, boxSize / 2, 0.5, 0)
	local count = Core.text(row, "Count", { font = F.bold, size = rowSize, colour = C.gold, alignX = Enum.TextXAlignment.Right, z = z })
	count.label.AnchorPoint = Vector2.new(1, 0)
	count.label.Position = UDim2.fromScale(1, 0)
	count.label.AutomaticSize = Enum.AutomaticSize.X
	count.label.Size = UDim2.fromScale(0, 1)
	local words = Core.text(row, "Words", { font = F.body, size = rowSize, colour = Kit.ROW_TEXT, alignX = Enum.TextXAlignment.Left, z = z })
	local wordsX = boxSize + px(TICK_GAP)
	words.label.Position = UDim2.fromOffset(wordsX, 0)
	words.label.TextTruncate = Enum.TextTruncate.AtEnd

	return {
		root = row,
		set = function(text: string, counted: string?, state: RowState)
			local done, carrying = state == "done", state == "carry"
			words.set(text)
			count.set(counted or "")
			count.label.Visible = counted ~= nil
			words.label.Size = UDim2.new(1, -wordsX - (if counted then px(COUNT_ROOM) else 0), 1, 0)
			local dim = done or state == "next"
			words.label.TextColor3 = if carrying then C.warn elseif dim then C.toneLight else Kit.ROW_TEXT
			count.label.TextColor3 = if dim then C.toneLight else C.gold
			tickBox.Visible = not carrying
			carry.Visible = carrying
			boxRim.Color = if done then C.goldRim else C.silver
			boxRim.Transparency = if done then 0 else 1 - TICK_RIM_ALPHA
			tick.Visible = done
		end,
	}
end

-- A row of key hints on a plate ("[T] Put away"), as the tool wheel and the spyglass show them
-- on keyboards and gamepads; set({}) hides it. Sizes are the canvas's for 13 px words.
export type Hint = { key: string?, words: string }
export type Hints = { root: Frame, set: (hints: { Hint }) -> () }

local HINT_DESIGN_TEXT = 13
local HINT_RADIUS = 14
local HINT_PAD = 20
local HINT_GAP = 26 -- between hints
local HINT_KEY_GAP = 8 -- between a key and its words
local HINT_KEY_HEIGHT = 24
local HINT_KEY_TEXT = 12

function Kit.hints(parent: Instance, name: string, height: number, textSize: number, z: number): Hints
	local k = textSize / HINT_DESIGN_TEXT
	local row = Kit.flow(parent, name, {
		height = height,
		radius = HINT_RADIUS,
		padLeft = math.round(HINT_PAD * k),
		padRight = math.round(HINT_PAD * k),
		gap = math.round(HINT_GAP * k),
	}, z)
	row.root.Visible = false
	return {
		root = row.root,
		set = function(hints: { Hint })
			for _, child in row.row:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			for i, hint in hints do
				local item = Core.frame(row.row, `Hint{i}`, z + 1)
				item.AutomaticSize = Enum.AutomaticSize.X
				item.Size = UDim2.fromOffset(0, height)
				item.LayoutOrder = i
				local list = Instance.new("UIListLayout")
				list.FillDirection = Enum.FillDirection.Horizontal
				list.VerticalAlignment = Enum.VerticalAlignment.Center
				list.SortOrder = Enum.SortOrder.LayoutOrder
				list.Padding = UDim.new(0, math.round(HINT_KEY_GAP * k))
				list.Parent = item
				if hint.key then
					local badge = Core.keyBadge(item, hint.key, math.round(HINT_KEY_HEIGHT * k), math.round(HINT_KEY_TEXT * k), z + 1)
					badge.LayoutOrder = 1
				end
				local words = Core.text(item, "Words", { font = F.semibold, size = textSize, colour = C.toneLight, z = z + 1 })
				words.label.AutomaticSize = Enum.AutomaticSize.X
				words.label.Size = UDim2.fromOffset(0, height)
				words.label.LayoutOrder = 2
				words.set(hint.words)
			end
			row.root.Visible = #hints > 0
		end,
	}
end

Kit.RULE_ALPHA = 0.35
Kit.COVER_ALPHA = 0.66 -- the night over a slot that can't be used now
Kit.COVER_ICON_SHARE = 0.38 -- the sun's size over the slot's

export type Side = "items" | "moves"
export type Tint = "silver" | "steel"

export type SlotSpec = {
	name: string,
	icon: string?, -- its GlassArt icon (default "tool" for items, "brand" for moves)
	key: string?, -- the key cap when the slot has no action (keyboards only)
	order: number,
	side: Side, -- items left of the divider, moves right of it (pad buttons on phones)
	tint: Tint?, -- the icon's colour at rest (default silver)
	action: string?, -- the input action it shows the keys of and presses when tapped or clicked
	renames: boolean?, -- on phones, setName changes the pad button's word too
}

Kit.commas = Format.commas

-- Whole minutes as a boost's ring prints them: 52m, 1h, 1h 20m.
function Kit.minutes(minutes: number): string
	local whole = math.max(0, math.ceil(minutes))
	if whole < 60 then
		return `{whole}m`
	end
	local hours, rest = whole // 60, whole % 60
	return if rest == 0 then `{hours}h` else `{hours}h {rest}m`
end

-- Money as the HUD prints it: 12,500 then 123K, 1.2M, 12M.
function Kit.short(n: number): string
	local whole = math.floor(n)
	if whole < SHORT_FROM then
		return Kit.commas(whole)
	elseif whole < 1e6 then
		return `{math.floor(whole / 1e3)}K`
	end
	local millions = whole / 1e6
	if millions < 10 then
		return string.format("%.1fM", math.floor(millions * 10) / 10)
	end
	return `{Kit.commas(math.floor(millions))}M`
end

Kit.metres = Format.metres

-- A number from server data, or nil when it isn't one.
function Kit.num(value: any): number?
	return if type(value) == "number" and value == value then value else nil
end

-- The atlas icon for a name the game uses ("Rifle", "pistols"), or nil.
function Kit.icon(name: string?): string?
	if name == nil then
		return nil
	end
	if Core.hasIcon(name) then
		return name
	end
	local lower = string.lower(name)
	if Core.hasIcon(lower) then
		return lower
	end
	return ICON_ALIASES[lower]
end

-- Makes `button` the on-screen button of an input action's binding (its
-- "Touch" one, or another the action lists), so pressing it is that input.
function Kit.bindButton(action: string, bindingName: string, button: GuiButton)
	task.spawn(function()
		local input = Movement.Inputs.waitFor(Players.LocalPlayer, action, INPUT_WAIT)
		local binding = input and input:FindFirstChild(bindingName)
		if binding == nil or not binding:IsA("InputBinding") then
			warn(`[Hud] the {action} input has no '{bindingName}' binding; its button can't press it`)
			return
		end
		binding.UIButton = button
	end)
end

-- The hover tag --------------------------------------------------------------

export type Tag = {
	show: (over: GuiObject, name: string, rarity: string?) -> (),
	refresh: (over: GuiObject, name: string, rarity: string?) -> (),
	hide: (over: GuiObject) -> (),
}

local function tagText(name: string, rarity: string?): string
	local words = Core.escape(name)
	local colour = if rarity then (Tokens.colour :: any)[rarity] else nil
	if rarity and typeof(colour) == "Color3" then
		words ..= `   <font color="#{colour:ToHex()}">{Core.escape(rarity)}</font>`
	end
	return words
end

-- One name tag for a group's buttons: shown above the one the mouse is over
-- (positioned by its centre, as Core.place leaves it).
function Kit.tag(group: Frame, z: number): Tag
	local plate = Core.plate(group, "NameTag", { radius = 8, glow = false, glass = 0.7, z = z })
	local root = plate.root
	root.AnchorPoint = Vector2.new(0.5, 1)
	root.AutomaticSize = Enum.AutomaticSize.X
	root.Size = UDim2.fromOffset(0, TAG_HEIGHT)
	root.Visible = false
	local label = Instance.new("TextLabel")
	label.Name = "Words"
	label.BackgroundTransparency = 1
	label.RichText = true
	label.FontFace = F.semibold
	label.TextSize = TAG_TEXT
	label.TextColor3 = C.text
	label.AutomaticSize = Enum.AutomaticSize.X
	label.Size = UDim2.fromScale(0, 1)
	label.ZIndex = z + 1
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, TAG_PAD)
	pad.PaddingRight = UDim.new(0, TAG_PAD)
	pad.Parent = label
	label.Parent = root

	local current: GuiObject? = nil
	local function show(over: GuiObject, name: string, rarity: string?)
		current = over
		label.Text = tagText(name, rarity)
		local centre = over.Position
		root.Position = UDim2.fromOffset(centre.X.Offset, centre.Y.Offset - over.Size.Y.Offset / 2 - TAG_GAP)
		root.Visible = true
	end
	return {
		show = show,
		refresh = function(over: GuiObject, name: string, rarity: string?)
			if current == over then
				show(over, name, rarity)
			end
		end,
		hide = function(over: GuiObject)
			if current == over then
				current = nil
				root.Visible = false
			end
		end,
	}
end

return Kit
