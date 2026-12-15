--!strict
--[[
	DialogueController.Fit: sizes a glass plate to what's in it. A plate can't
	be AutomaticSize: its glow hangs past its edges, and a frame sized to fit
	its descendants then grows without end (Studio, 2026-12-14). So the plate
	keeps a set size that follows its list's laid-out content along one side.

	  Fit.follow(plate, list, axis, pad, options?)
	      axis: the side that follows ("X" | "Y"); the other keeps its size
	      pad: design px round the content, at each end of that side
	      options.least: the plate's shortest length along that side
	      options.after: design px kept past the content, for a piece
	        pinned to the plate's far end outside the list
]]

export type Options = { least: number?, after: number? }

local Fit = {}

function Fit.follow(plate: GuiObject, list: UIListLayout, axis: "X" | "Y", pad: number, options: Options?)
	local least = if options then options.least or 0 else 0
	local after = if options then options.after or 0 else 0
	local function fit()
		-- The plate's fixed side gives the screen's scale over the design's pixels.
		local fixedDesign = if axis == "X" then plate.Size.Y.Offset else plate.Size.X.Offset
		local fixedScreen = if axis == "X" then plate.AbsoluteSize.Y else plate.AbsoluteSize.X
		if fixedDesign <= 0 or fixedScreen <= 0 then
			return
		end
		local scale = fixedScreen / fixedDesign
		local content = if axis == "X" then list.AbsoluteContentSize.X else list.AbsoluteContentSize.Y
		local length = math.max(least, math.ceil(content / scale + 2 * pad + after))
		plate.Size = if axis == "X" then UDim2.fromOffset(length, fixedDesign) else UDim2.fromOffset(fixedDesign, length)
	end
	list:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	plate:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
end

return Fit
