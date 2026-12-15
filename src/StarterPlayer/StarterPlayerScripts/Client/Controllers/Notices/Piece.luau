--!strict
--[[
	Piece: one popup's frame, moved, scaled and faded as one every frame. A
	private part of Notices.

	  Piece.new(parent, name, pivot, z?, own?) -> Piece
	      a frame the caller sizes and places with piece.place(x, y, w, h)
	      (design pixels, top-left corner); it scales about `pivot` (0..1 of
	      its own size: (0, 0.5) grows from its left middle). `own` is a part
	      that fades itself (the fade leaves it alone)
	  piece.draw(alpha, scale?, dx?, dy?)   alpha 0 hides it; dx, dy move it
	      from its place
	  piece.restyle(change)   recolours parts at full strength, then fades
	      them again (the fade remembers each part's own transparency)
]]

local Core = require(script:FindFirstAncestor("Client").Ui.Glass.Core)

local Piece = {}

export type Piece = {
	root: Frame,
	place: (x: number, y: number, w: number, h: number) -> (),
	draw: (alpha: number, scale: number?, dx: number?, dy: number?) -> (),
	restyle: (change: () -> ()) -> (),
	shown: () -> boolean,
}

function Piece.new(parent: Instance, name: string, pivot: Vector2, z: number?, own: Instance?): Piece
	local root = Core.frame(parent, name, z)
	root.AnchorPoint = pivot
	root.Visible = false
	local scaler = Instance.new("UIScale")
	scaler.Parent = root
	local fader: Core.Fader? = nil -- made on the first draw, once the caller has built its parts
	local base = Vector2.zero
	local alphaNow, scaleNow, dxNow, dyNow = -1, 1, 0, 0

	local function move()
		root.Position = UDim2.fromOffset(base.X + dxNow, base.Y + dyNow)
	end

	local function place(x: number, y: number, w: number, h: number)
		root.Size = UDim2.fromOffset(w, h)
		base = Vector2.new(x + pivot.X * w, y + pivot.Y * h)
		move()
	end

	local function draw(alpha: number, scale: number?, dx: number?, dy: number?)
		local a = math.clamp(alpha, 0, 1)
		if a <= 0 then
			if root.Visible then
				root.Visible = false
			end
			alphaNow = 0
			return
		end
		local f = fader or Core.fader(root, own)
		fader = f
		if not root.Visible then
			root.Visible = true
		end
		if a ~= alphaNow then
			f.set(a)
			alphaNow = a
		end
		local s = scale or 1
		if s ~= scaleNow then
			scaler.Scale = s
			scaleNow = s
		end
		local x, y = dx or 0, dy or 0
		if x ~= dxNow or y ~= dyNow then
			dxNow, dyNow = x, y
			move()
		end
	end

	local function restyle(change: () -> ())
		local f = fader
		if f == nil then
			change()
			return
		end
		f.set(1)
		change()
		f.snapshot()
		f.set(math.max(alphaNow, 0))
	end

	return {
		root = root,
		place = place,
		draw = draw,
		restyle = restyle,
		shown = function()
			return root.Visible
		end,
	}
end

return Piece
