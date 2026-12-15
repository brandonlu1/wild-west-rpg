--!strict
--[[
	Spyglass: the view while the spyglass is at the eye, as on the "HUD, the
	remaining pieces" canvas: the world dark round a round glass (the field
	of view narrows through it: ToolController, AimController), the plate's
	silver rim and a thin reticle, and under the glass what it rests on
	("WANTED / Silas Crane / $400 bounty · Dustwater saloon · 1.4 km"). Only
	the vitals stay up meanwhile (Hud).

	Marking for the posse: the Fire input (a click, RT) on keyboards and
	gamepads, with the keys in a row at the foot; on phones a MARK button
	where Fire was, and CLOSE where Dodge was to put the glass away.

	Data, from the server's hud bit (ScreenController.claimHud):
	  "Spyglass"  { kicker?, looking, detail? }   what the glass rests on

	A private part of Hud (Hud.spyglass).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(UiFolder.Keys)
local Kit = require(script.Parent.Kit)
local Pad = require(script.Parent.Pad)

local Spyglass = {}

local C = Core.C
local F = Core.F

local DARK = 0.76 -- the world outside the glass: black at this opacity (the canvas's brightness .24)
local FAR = 4000 -- px the dark reaches out from the glass: past any screen's edge
local RIM_ALPHA = 0.64
local RIM_THICKNESS = 1.5
local EDGE_ALPHA = 0.24
local EDGE_SHARE = 0.03 -- the inner edge light's inset, for the radius
local RETICLE_ALPHA = 0.6
local RETICLE_ARM = 0.22 -- for the radius
local READ_RADIUS = 20
local KICKER_TRACKING = 0.2
local NAME_TRACKING = 0.04
local READ_GAP_PER_NAME = 0.32 -- the reading's row gap for its name's size
local HINT_HEIGHT = 44
local UNDER_HUD = 0 -- under the HUD's parts (z 1 and up): the vitals that stay up are drawn over the dark
local FIRE = "Fire"
local TOOL = "Tool"
local INPUT_WAIT = 30

export type Lens = {
	set: (share: number) -> (),
	setReading: (data: any?) -> (),
	onClose: (fn: () -> ()) -> (),
	setMode: (mode: Keys.Mode) -> (),
	shown: () -> boolean,
}

function Spyglass.new(gui: Instance, layout: HudLayout.Layout, request: (intent: string) -> ()): Lens
	local l = layout.lens
	local texts = layout.text
	local root = Core.frame(gui, "Spyglass", UNDER_HUD)
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false
	local group = HudLayout.group(root, layout.anchors.middle, layout)
	group.Name = "Lens"

	-- The dark: one round frame's stroke reaching past any screen's edge, so there is no seam.
	local glass = Core.frame(group, "Glass", 1)
	Core.place(glass, l.x - l.radius, l.y - l.radius, 2 * l.radius, 2 * l.radius)
	Core.corner(glass, UDim.new(0.5, 0))
	local dark = Core.stroke(glass, C.black, FAR, 1)

	local sight = Core.frame(group, "Sight", 2)
	sight.Size = UDim2.fromScale(1, 1)
	local rim = Core.frame(sight, "Rim", 2)
	Core.place(rim, l.x - l.radius, l.y - l.radius, 2 * l.radius, 2 * l.radius)
	Core.corner(rim, UDim.new(0.5, 0))
	Core.stroke(rim, C.silver, RIM_THICKNESS, 1 - RIM_ALPHA)
	local inset = math.round(l.radius * EDGE_SHARE)
	local edge = Core.frame(sight, "Edge", 2)
	Core.place(edge, l.x - l.radius + inset, l.y - l.radius + inset, 2 * (l.radius - inset), 2 * (l.radius - inset))
	Core.corner(edge, UDim.new(0.5, 0))
	Core.stroke(edge, C.toneLight, 1, 1 - EDGE_ALPHA)
	local arm = math.round(l.radius * RETICLE_ARM)
	for i, line in { { -l.reticle - arm, 0, arm, 1 }, { l.reticle, 0, arm, 1 }, { 0, -l.reticle - arm, 1, arm }, { 0, l.reticle, 1, arm } } do
		local f = Core.frame(sight, `Reticle{i}`, 2)
		f.BackgroundColor3 = C.silverHi
		f.BackgroundTransparency = 1 - RETICLE_ALPHA
		f.Position = UDim2.fromOffset(l.x + line[1], l.y + line[2])
		f.Size = UDim2.fromOffset(line[3], line[4])
	end

	-- What the glass rests on.
	local reading = Kit.flow(sight, "Reading", {
		height = l.readH,
		radius = READ_RADIUS,
		padLeft = l.readPad,
		padRight = l.readPad,
		gap = 0,
	}, 3)
	reading.root.AnchorPoint = Vector2.new(0.5, 0)
	reading.root.Position = UDim2.fromOffset(l.x, l.y + l.radius + l.gap)
	reading.root.Visible = false
	local column = Core.frame(reading.row, "Column", 4)
	column.AutomaticSize = Enum.AutomaticSize.X
	column.Size = UDim2.fromOffset(0, l.readH)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, math.round(texts.lensName * READ_GAP_PER_NAME))
	list.Parent = column
	local function line(name: string, options: Core.TextOptions, order: number): Core.Text
		local t = Core.text(column, name, options)
		t.label.AutomaticSize = Enum.AutomaticSize.X
		t.label.Size = UDim2.fromOffset(0, options.size)
		t.label.LayoutOrder = order
		return t
	end
	local kicker = line("Kicker", { font = F.display, size = texts.lensKicker, colour = C.gold, tracking = KICKER_TRACKING, caps = true, z = 4 }, 1)
	local looking = line("Name", { font = F.display, size = texts.lensName, colour = C.silverHi, tracking = NAME_TRACKING, z = 4 }, 2)
	local detail = line("Detail", { font = F.body, size = texts.lensSub, colour = C.toneLight, z = 4 }, 3)

	local hints = Kit.hints(sight, "Keys", HINT_HEIGHT, texts.hint, 3)
	hints.root.AnchorPoint = Vector2.new(0.5, 0)
	hints.root.Position = UDim2.fromOffset(l.x, l.hintY)
	local markCaps, toolCaps = Keys.forAction(FIRE), Keys.forAction(TOOL)
	local function setMode(mode: Keys.Mode)
		local mark, close = Keys.pick(markCaps, mode), Keys.pick(toolCaps, mode)
		local shown: { Kit.Hint } = {}
		if mark then
			table.insert(shown, { key = mark, words = "Mark for posse" })
		end
		if close then
			table.insert(shown, { key = close, words = "Put away" })
		end
		hints.set(shown)
	end
	setMode(Keys.mode())

	local share = 0
	local closer: (() -> ())? = nil
	local function mark()
		if share >= 1 then
			request("Spyglass.Mark")
		end
	end

	-- Phones: MARK where Fire was and CLOSE where Dodge was (the pad's own buttons step aside).
	-- Its own anchored group on the screen-wide root: inside the lens's group it would be scaled twice.
	local padGroup: Frame? = nil
	local fireSpot, dodgeSpot = layout.pad.Fire, layout.pad.Dodge
	if fireSpot and dodgeSpot then
		padGroup = HudLayout.group(root, layout.anchors.pad, layout)
		padGroup.Name = "LensPad"
		padGroup.ZIndex = 3
		local markButton = Pad.round(padGroup, "Mark", fireSpot, { icon = "pin", label = "Mark", fire = true }, texts.pad)
		markButton.button.Activated:Connect(mark)
		local closeButton = Pad.round(padGroup, "Close", dodgeSpot, { icon = "close", label = "Close" }, texts.pad)
		closeButton.button.Activated:Connect(function()
			if closer then
				closer()
			end
		end)
	end

	task.spawn(function()
		local fire = Movement.Inputs.waitFor(Players.LocalPlayer, FIRE, INPUT_WAIT)
		if fire == nil then
			warn(`[Hud] no {FIRE} input; the spyglass can't mark by key`)
			return
		end
		fire.Pressed:Connect(mark)
	end)

	return {
		set = function(s: number)
			s = math.clamp(s, 0, 1)
			if s == share then
				return
			end
			share = s
			root.Visible = s > 0
			dark.Transparency = 1 - DARK * s
			sight.Visible = s >= 1
			if padGroup then
				padGroup.Visible = s >= 1
			end
		end,
		setReading = function(data: any?)
			local name = if type(data) == "table" and data.looking ~= nil then tostring(data.looking) else nil
			reading.root.Visible = name ~= nil
			if name == nil or type(data) ~= "table" then
				return
			end
			looking.set(name)
			kicker.set(if data.kicker ~= nil then tostring(data.kicker) else "")
			kicker.label.Visible = data.kicker ~= nil
			detail.set(if data.detail ~= nil then tostring(data.detail) else "")
			detail.label.Visible = data.detail ~= nil
		end,
		onClose = function(fn: () -> ())
			closer = fn
		end,
		setMode = setMode,
		shown = function(): boolean
			return share > 0
		end,
	}
end

return Spyglass
