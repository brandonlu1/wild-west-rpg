--!strict
--[[
	DialogueController.Fade: one piece of the talk screen that fades as a
	whole (Glass.Core.fader) while its look can still change: restyle makes
	the change at full strength, then fades the new look back to where the
	piece was. A piece at nothing is hidden, so it catches no clicks.

	  Fade.new(root, exclude?) -> Fade  built at its full look, starts hidden;
	                                    `exclude` (and what's in it) is left alone
	  fade.set(alpha)                   0 hidden .. 1 whole
	  fade.alpha() -> number
	  fade.restyle(change)              change(): look changes (setLook, colours)
]]

local Core = require(script:FindFirstAncestor("Client").Ui.Glass.Core)

local HIDDEN_BELOW = 0.002

export type Fade = {
	set: (alpha: number) -> (),
	alpha: () -> number,
	restyle: (change: () -> ()) -> (),
}

local Fade = {}

function Fade.new(root: GuiObject, exclude: Instance?): Fade
	local fader = Core.fader(root, exclude)
	local current = 1
	local function set(alpha: number)
		if alpha == current then
			return
		end
		current = alpha
		fader.set(alpha)
		root.Visible = alpha > HIDDEN_BELOW
	end
	set(0)
	return {
		set = set,
		alpha = function()
			return current
		end,
		restyle = function(change: () -> ())
			fader.set(1)
			change()
			fader.snapshot()
			fader.set(current)
		end,
	}
end

return Fade
