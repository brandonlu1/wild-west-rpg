--!strict
--[[
	Pad: the round touch buttons on phones, at HudLayout.PHONE.pad's spots
	(clear of Roblox's thumbstick and jump button), as on the HUD canvas's
	phone board. Each is an input action's on-screen button: its Touch
	binding, or the one named. They show whatever the input: on a phone they
	are the only place those moves, cooldowns and the magazine are drawn.

	  pad.button(action, spec) -> PadButton?
	      nil when this layout has no spot for the action (PC). Driven with
	      the Slot methods; Ammo draws its own count in the Load button.

	MovementController makes Fire, Aim, Burst, Roll, Crouch and Sprint
	(Hud.padButton), Hud.slot the moves (Brand, Dash), Ammo the Load one.

	A private part of Hud.
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Bars = require(UiFolder.Glass.Bars)
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Kit = require(script.Parent.Kit)

local Pad = {}

local C = Core.C
local F = Core.F
local T = Core.T

local EDGE = 4
local ICON_SHARE = 0.41 -- the icon's size over the button's (the canvas: 26 on 64)
local ICON_MIN = 21
local FIRE_ICON_SHARE = 0.42
local LABELLED_ICON_Y = 0.44 -- a labelled button's icon centre, down its height
local LABEL_LIFT = 0.17 -- the label's bottom, up from the button's bottom
local LABEL_TRACKING = 0.1
local PRESS = 0.92
local COOLING_ICON = 0.45
local SWEEP_STEP = 1e-3 -- smaller cooldown changes than this don't redraw the sweep

export type ButtonSpec = {
	icon: string?, -- none: the caller draws inside it
	label: string?, -- a word under the icon ("Aim")
	fire: boolean?, -- the big gold FIRE look
	tint: Kit.Tint?,
	binding: string?, -- the input binding it becomes (default "Touch")
	renames: boolean?, -- setName changes its word (default: the word stays)
}

export type PadButton = {
	button: GuiButton,
	plate: Core.Plate,
	setVisible: (on: boolean) -> (),
	setName: (name: string) -> (),
	setIcon: (name: string) -> (),
	setRarity: (rarity: string?) -> (),
	setLit: (on: boolean) -> (),
	setCooldown: (left: number, total: number) -> (),
}

export type Pad = {
	button: (action: string, spec: ButtonSpec) -> PadButton?,
	has: (action: string) -> boolean,
}

function Pad.new(gui: Instance, layout: HudLayout.Layout): Pad
	local right = HudLayout.group(gui, layout.anchors.pad, layout)
	right.Name = "Pad"
	local left = HudLayout.group(gui, layout.anchors.padLeft, layout)
	left.Name = "PadLeft"
	local taken: { [string]: boolean } = {}

	local function button(action: string, spec: ButtonSpec): PadButton?
		local spot = layout.pad[action]
		if spot == nil then
			return nil
		end
		assert(not taken[action], `Hud: the pad already has a {action} button`)
		taken[action] = true
		local size = spot.size
		local plate = Core.plate(if HudLayout.LEFT_PAD[action] then left else right, action .. "Button", {
			radius = size / 2,
			edge = EDGE,
			round = true,
			button = true,
			z = 2,
		})
		local root = plate.root :: TextButton
		Core.place(root, spot.x, spot.y, size, size)
		Core.pressable(root, 1, PRESS)

		local fire = spec.fire == true
		local restColour = if fire then C.goldHi elseif spec.tint == "steel" then C.steel else C.silverHi
		local restLook: Core.Look = if fire then "selected" else "idle"

		local icon: ImageLabel? = nil
		local ownIcon: string? = nil
		local iconShown: string? = nil
		if spec.icon then
			local name = Kit.icon(spec.icon)
			if name == nil then
				error(`Hud.padButton '{action}': no icon '{spec.icon}' in GlassArt.icons`, 2)
			end
			local iconSize = math.max(ICON_MIN, math.round(size * (if fire then FIRE_ICON_SHARE else ICON_SHARE)))
			local i = Core.icon(root, name, iconSize, restColour, 3)
			if spec.label then
				i.Position = UDim2.fromScale(0.5, LABELLED_ICON_Y)
			end
			icon, ownIcon, iconShown = i, name, name
		end
		local words: Core.Text? = nil
		if spec.label then
			local text = Core.text(root, "Label", {
				font = F.display,
				size = layout.text.pad,
				colour = C.toneLight,
				tracking = LABEL_TRACKING,
				caps = true,
				z = 3,
			})
			text.label.AnchorPoint = Vector2.new(0.5, 1)
			text.label.Position = UDim2.fromScale(0.5, 1 - LABEL_LIFT)
			text.label.Size = UDim2.new(1, 0, 0, layout.text.pad)
			text.set(spec.label)
			words = text
		end

		local sweep = Bars.sweep(root, 0, true, 4)
		local seconds = Core.text(root, "Seconds", { font = F.bold, size = layout.text.cd, colour = C.white, shadow = 0.2, z = 5 })
		seconds.label.Size = UDim2.fromScale(1, 1)
		seconds.label.Visible = false
		Kit.bindButton(action, spec.binding or "Touch", root)

		local lit, cooling = false, false
		local shownSeconds, shownShare = 0, 0
		local function paint()
			plate.setLook(if lit then "selected" else restLook)
			local i = icon
			if i then
				i.ImageColor3 = if lit then C.gold else restColour
				i.ImageTransparency = if cooling then COOLING_ICON else 0
			end
		end
		paint()

		return {
			button = root,
			plate = plate,
			setVisible = function(on: boolean)
				if on ~= root.Visible then
					root.Visible = on
				end
			end,
			-- A pad button keeps its own word unless its spec says it renames.
			setName = function(name: string)
				if words and spec.renames then
					words.set(name)
				end
			end,
			setIcon = function(wanted: string?)
				local i = icon
				local name = Kit.icon(wanted) or ownIcon
				if i and name and name ~= iconShown then
					iconShown = name
					Core.setIcon(i, name)
				end
			end,
			setRarity = function(_rarity: string?) end,
			setLit = function(on: boolean)
				if on ~= lit then
					lit = on
					if on then
						plate.ring(C.goldRim, T.selRing)
					end
					paint()
				end
			end,
			setCooldown = function(left: number, total: number)
				local share = if total > 0 then math.clamp(left / total, 0, 1) else 0
				if math.abs(share - shownShare) > SWEEP_STEP or (share == 0) ~= (shownShare == 0) then
					shownShare = share
					sweep.set(share)
				end
				local whole = if left > 0 then math.ceil(left) else 0
				if whole ~= shownSeconds then
					shownSeconds = whole
					seconds.label.Visible = whole > 0
					if whole > 0 then
						seconds.set(tostring(whole))
					end
				end
				local now = left > 0
				if now ~= cooling then
					cooling = now
					if not now then
						plate.ring(C.goldRim, T.ready)
					end
					paint()
				end
			end,
		}
	end

	return {
		button = button,
		has = function(action: string): boolean
			return layout.pad[action] ~= nil
		end,
	}
end

return Pad
