--!strict
--[[
	MenuButton: the HUD's round-cornered glass button into a hub tab, as on
	the HUD canvas: its icon (gold on hover) and the key that opens the tab
	in a cap hanging below. The HUD's menu (Hud/Corner) uses it, and so does
	the bag that holds tucked invites on PC, which has no menu (Notices/Cards).

	  MenuButton.new(parent?, spec) -> MenuButton
	      spec: { name, icon, size, iconSize, keySize, z? }; the caller places
	      button.root (or parents it later) and connects its Activated
	  button.setCaps(caps)   the keyboard's and the gamepad's key text
	  button.setMode(mode)   which of the two shows (none on touch)
]]

local Core = require(script.Parent.Core)
local Keys = require(script.Parent.Parent.Keys)

local MenuButton = {}

local C = Core.C

-- The canvas's button, 56 px across; other sizes scale these.
local DESIGN_SIZE = 56
local RADIUS = 14
local EDGE = 4
local CAP_PER_TEXT = 20 / 11 -- the cap's height for its text size
local CAP_DROP = 11 -- px the cap hangs below the button
local HOVER_GROW = 1.06
local PRESS_SHRINK = 0.96

export type Spec = {
	name: string,
	icon: string, -- a GlassArt icon
	size: number,
	iconSize: number,
	keySize: number, -- the cap's text size
	z: number?,
}

export type MenuButton = {
	root: TextButton,
	setCaps: (caps: Keys.Caps) -> (),
	setMode: (mode: Keys.Mode) -> (),
}

function MenuButton.new(parent: Instance?, spec: Spec): MenuButton
	local k = spec.size / DESIGN_SIZE
	local z = spec.z or 2
	local plate = Core.plate(parent, spec.name, {
		radius = math.round(RADIUS * k),
		edge = math.max(2, math.round(EDGE * k)),
		button = true,
		z = z,
	})
	local root = plate.root :: TextButton
	root.Size = UDim2.fromOffset(spec.size, spec.size)
	local icon = Core.icon(root, spec.icon, spec.iconSize, C.silverHi, z + 1)
	Core.pressable(root, HOVER_GROW, PRESS_SHRINK, function(over: boolean)
		plate.setLook(if over then "hover" else "idle")
		icon.ImageColor3 = if over then C.gold else C.silverHi
	end)
	local cap = Core.frame(root, "Cap", z + 2)
	cap.AnchorPoint = Vector2.new(0.5, 1)
	cap.Position = UDim2.new(0.5, 0, 1, CAP_DROP * k)

	local caps: Keys.Caps = { keyboard = nil, gamepad = nil }
	local mode: Keys.Mode = Keys.mode()
	local function renderCap()
		cap:ClearAllChildren()
		local text = Keys.pick(caps, mode)
		cap.Visible = text ~= nil
		if text then
			local badge = Core.keyBadge(cap, text, math.round(spec.keySize * CAP_PER_TEXT), spec.keySize, z + 2)
			cap.Size = badge.Size
		end
	end
	renderCap()

	return {
		root = root,
		setCaps = function(newCaps: Keys.Caps)
			caps = newCaps
			renderCap()
		end,
		setMode = function(newMode: Keys.Mode)
			mode = newMode
			renderCap()
		end,
	}
end

return MenuButton
