--!strict
--[[
	DialogueController.Screen: the talk screen's own ScreenGui (the approved
	talk screen). Under the pieces: a night shade rising from the bottom edge
	and a soft darkening of the lower corners, both coming in with the camera,
	and a catcher (a click or a tap anywhere goes on; it frees the mouse).
	Over them: the leave X in the top right corner, and the HUD groups the
	pieces are built in.

	  Screen.new(parent, layout, onTap, onLeave) -> Screen
	  screen.groups              bottom, bottomRight, topRight, top, centre
	  screen.setOpen(on)
	  screen.setKeys(mode)       the X's key cap (Esc, or B on a gamepad)
	  screen.step(shade, alpha)  shade: how far in the camera is; alpha: the X's
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(UiFolder.Keys)
local Fade = require(script.Parent.Fade)
local KeyCap = require(script.Parent.KeyCap)
local Layout = require(script.Parent.Layout)

local C = Core.C

local DISPLAY_ORDER = 12 -- with the other screens, under the toasts (Notices)
-- The canvas's shade, top to bottom: clear to halfway, then night .4 at 72% and .8 at the edge.
local SHADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 1),
	NumberSequenceKeypoint.new(0.72, 0.6),
	NumberSequenceKeypoint.new(1, 0.2),
})
-- And its radial-gradient(130% 100% at 40% 35%, transparent 55%, night .38). The atlas vignette
-- is clear inside 0.71 of its half-size, so spread over 0.72 of that ellipse it darkens the
-- screen's corners and edges as the canvas does (within .02).
local VIGNETTE_CENTRE = Vector2.new(0.4, 0.35)
local VIGNETTE_ELLIPSE = Vector2.new(1.3, 1)
local VIGNETTE_SPREAD = 0.72
local VIGNETTE_A = 0.38
local LEAVE_RADIUS = 14
local LEAVE_EDGE = 4
local CROSS_REACH = 11 / 24 -- the canvas's X: strokes 11 of its 24 units each way, 2 wide
local CROSS_WEIGHT = 2 / 24
local CAP_BELOW = 11 -- px the key cap hangs below the X

export type Groups = { bottom: Frame, bottomRight: Frame, topRight: Frame, top: Frame, centre: Frame }

export type Screen = {
	groups: Groups,
	setOpen: (on: boolean) -> (),
	setKeys: (mode: Keys.Mode) -> (),
	step: (shade: number, alpha: number) -> (),
}

local Screen = {}

local function group(gui: ScreenGui, anchor: HudLayout.Anchor, z: number): Frame
	local g = HudLayout.group(gui, anchor)
	g.ZIndex = z
	return g
end

-- Two round-ended strokes crossing in the middle of `parent`, `side` px across.
local function cross(parent: GuiObject, side: number, colour: Color3): { Frame }
	local weight = side * CROSS_WEIGHT
	local length = side * CROSS_REACH * math.sqrt(2) + weight -- round caps reach past each end
	local strokes = {}
	for i, angle in { 45, -45 } do
		local stroke = Core.frame(parent, `Stroke{i}`, 2)
		stroke.AnchorPoint = Vector2.new(0.5, 0.5)
		stroke.Position = UDim2.fromScale(0.5, 0.5)
		stroke.Size = UDim2.fromOffset(length, weight)
		stroke.Rotation = angle
		stroke.BackgroundColor3 = colour
		stroke.BackgroundTransparency = 0
		Core.corner(stroke)
		strokes[i] = stroke
	end
	return strokes
end

function Screen.new(parent: Instance, layout: Layout.Layout, onTap: () -> (), onLeave: () -> ()): Screen
	local gui = HudLayout.screen("Talk", DISPLAY_ORDER)
	gui.Enabled = false

	local shade = Core.frame(gui, "Shade", 0)
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = C.night
	Core.gradient(shade, nil, SHADE, 90)
	local vignette = Core.atlasImage(gui, "Vignette", Core.Art.vignette, 0)
	vignette.AnchorPoint = Vector2.new(0.5, 0.5)
	vignette.Position = UDim2.fromScale(VIGNETTE_CENTRE.X, VIGNETTE_CENTRE.Y)
	vignette.Size = UDim2.fromScale(2 * VIGNETTE_SPREAD * VIGNETTE_ELLIPSE.X, 2 * VIGNETTE_SPREAD * VIGNETTE_ELLIPSE.Y)
	vignette.ImageColor3 = C.night
	vignette.ImageTransparency = 1

	local catcher = Instance.new("TextButton")
	catcher.Name = "Catcher"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Selectable = false
	catcher.Size = UDim2.fromScale(1, 1)
	catcher.ZIndex = 1
	catcher.Modal = true
	catcher.Parent = gui
	catcher.Activated:Connect(onTap)

	local groups: Groups = {
		bottom = group(gui, "bottom", 2),
		bottomRight = group(gui, "bottomRight", 3),
		topRight = group(gui, "topRight", 4),
		top = group(gui, "top", 5),
		centre = group(gui, "centre", 6),
	}

	-- Leave: a glass X with its key cap hanging below.
	local box = layout.leave
	local plate = Core.plate(groups.topRight, "Leave", { radius = LEAVE_RADIUS, edge = LEAVE_EDGE, button = true, z = 2 })
	local button = plate.root :: TextButton
	button.Selectable = false
	Core.place(button, box.x, box.y, box.w, box.h)
	local strokes = cross(button, layout.icons.cross, C.silverHi)
	local cap = KeyCap.new(button, layout, 3, function(badge)
		badge.AnchorPoint = Vector2.new(0.5, 1)
		badge.Position = UDim2.new(0.5, 0, 1, CAP_BELOW)
	end)
	local fade = Fade.new(button)
	local hovered = false
	local mode: Keys.Mode = Keys.mode()
	local function paint()
		fade.restyle(function()
			plate.setLook(if hovered then Layout.LOOKS.hover else "idle")
			for _, stroke in strokes do
				stroke.BackgroundColor3 = if hovered then C.gold else C.silverHi
			end
			cap.set(if mode == "keyboard"
				then Keys.text(Enum.KeyCode.Escape)
				elseif mode == "gamepad" then Keys.text(Enum.KeyCode.ButtonB)
				else nil)
		end)
	end
	Core.pressable(button, 1.06, 0.96, function(on)
		hovered = on
		paint()
	end)
	button.Activated:Connect(onLeave)
	paint()

	gui.Parent = parent
	return {
		groups = groups,
		setOpen = function(on: boolean)
			gui.Enabled = on
		end,
		setKeys = function(newMode: Keys.Mode)
			mode = newMode
			paint()
		end,
		step = function(shadeAlpha: number, alpha: number)
			shade.BackgroundTransparency = 1 - shadeAlpha
			vignette.ImageTransparency = 1 - VIGNETTE_A * shadeAlpha
			fade.set(alpha)
		end,
	}
end

return Screen
