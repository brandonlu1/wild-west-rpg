--!strict
--[[
	DialogueController.KeyCap: one button's key cap, rebuilt when what it
	shows changes (a gamepad picked up, the highlight moved). Phones show
	none (Layout.keycaps). Inside a Fade, set it through fade.restyle so the
	new cap fades with its button.

	  KeyCap.new(parent, layout, z, place, face?, ink?) -> KeyCap
	      place(badge): puts the built badge where it goes (its size is set)
	  cap.set(text?)   nil: no cap
]]

local Core = require(script:FindFirstAncestor("Client").Ui.Glass.Core)
local Layout = require(script.Parent.Layout)

export type KeyCap = { set: (text: string?) -> () }

local KeyCap = {}

function KeyCap.new(
	parent: Instance,
	layout: Layout.Layout,
	z: number,
	place: (badge: Frame) -> (),
	face: Color3?,
	ink: Color3?
): KeyCap
	local badge: Frame? = nil
	local shown: string? = nil
	return {
		set = function(text: string?)
			local wanted = if layout.keycaps then text else nil
			if wanted == shown then
				return
			end
			shown = wanted
			if badge then
				badge:Destroy()
				badge = nil
			end
			if wanted then
				local b = Core.keyBadge(parent, wanted, layout.cap.size, layout.cap.font, z, face, ink)
				place(b)
				badge = b
			end
		end,
	}
end

return KeyCap
