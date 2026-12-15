--!strict
--[[
	Glass.Close: the menu shell's close button, for every glass window that
	closes with an X (the shell, the trade window): a silver glass square
	with the cross, its rim and glow turning red under the pointer, and the
	gamepad's B in a cream badge on its corner while a gamepad is in use.

	  Close.new(parent, size, radius) -> close   size: its side
	  close.root            the TextButton (place it; wire Activated)
	  close.showBadge(on)   the B badge
]]

local Core = require(script.Parent.Core)

local Close = {}

local C = Core.C
local F = Core.F
local ART = Core.Art.plate

local FILL, RIM, GLOW = 0.06, 0.38, 0.42
local CROSS = 0.6 -- of the side
local BADGE, BADGE_OUT, BADGE_TEXT = 22, 9, 12 -- the B badge's side, how far it sits past the corner, its letter

export type Close = {
	root: TextButton,
	showBadge: (on: boolean) -> (),
}

function Close.new(parent: Instance, size: number, radius: number): Close
	local root = Instance.new("TextButton")
	root.Name = "Close"
	root.Text = ""
	root.AutoButtonColor = false
	root.BackgroundTransparency = 1
	root.ZIndex = 3
	root.Size = UDim2.fromOffset(size, size)
	root.Parent = parent
	local glow = Core.slice(root, ART, "glow", radius, C.warn, 1, 3)
	local fill = Core.slice(root, ART, "fill", radius, C.silver, 1 - FILL, 3)
	local rim = Core.slice(root, ART, "rim", radius, C.silver, Core.rimTransparency(RIM, radius / ART.big, 1), 3)
	local cross = Core.sprite(root, "cross", size * CROSS, C.silverHi, 4)
	cross.Position = UDim2.fromScale(0.5, 0.5)
	cross.Rotation = 45
	Core.pressable(root, 1.06, 0.96, function(on)
		cross.ImageColor3 = if on then C.white else C.silverHi
		rim.ImageColor3 = if on then C.warn else C.silver
		glow.ImageTransparency = if on then 1 - GLOW else 1
		fill.ImageTransparency = 1 - FILL
	end)

	local badge = Core.frame(root, "PadB", 5)
	badge.AnchorPoint = Vector2.new(0, 1)
	badge.Position = UDim2.new(0, -BADGE_OUT, 1, BADGE_OUT)
	badge.Size = UDim2.fromOffset(BADGE, BADGE)
	badge.BackgroundTransparency = 0
	badge.BackgroundColor3 = C.cream
	Core.corner(badge)
	local letter = Core.text(badge, "Label", { font = F.bold, size = BADGE_TEXT, colour = C.onCream, z = 5 })
	letter.label.Size = UDim2.fromScale(1, 1)
	letter.set("B")
	badge.Visible = false

	return {
		root = root,
		showBadge = function(on: boolean)
			badge.Visible = on
		end,
	}
end

return Close
