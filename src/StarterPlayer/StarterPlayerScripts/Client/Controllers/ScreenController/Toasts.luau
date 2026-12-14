--!strict
--[[
	Toasts: short glass notes stacked in the top-right corner (the top
	middle on phones), newest on top. A few show at once (HudLayout's
	toasts.most, p9: two); the rest wait their turn, oldest dropped first.
	A private part of ScreenController.

	  Toasts.new(gui) -> toasts
	  toasts.push(text, tone?)   tone "good" | "bad" | nil
]]

local TextService = game:GetService("TextService")

local Ui = require(script:FindFirstAncestor("Client").Ui)
local Core = require(script:FindFirstAncestor("Client").Ui.Glass.Core)

local Toasts = {}

local Glass = Ui.Glass
local HudLayout = Ui.HudLayout
local C = Glass.C
local T = Glass.T

local QUEUE_MOST = 8
local MAX_LINES = 3

type Tone = "good" | "bad"
local TONE: { [string]: { icon: string, colour: Color3, look: Core.Look } } = {
	good = { icon = "check", colour = C.gold, look = "hover" },
	bad = { icon = "warn", colour = C.warn, look = "warn" },
}

export type Toasts = { push: (text: string, tone: string?) -> () }

type Live = { holder: Frame, height: number }

function Toasts.new(gui: ScreenGui): Toasts
	local layout = HudLayout.current()
	local spec = layout.toasts
	local textSize = layout.text.toast
	local padX = math.round(spec.h * 0.36)
	local iconSize = math.round(spec.h * 0.42)

	local group = HudLayout.group(gui, layout.anchors.toasts, layout)
	group.Name = "Toasts"
	local stack = Core.frame(group, "Stack")
	stack.Position = UDim2.fromOffset(spec.x, spec.y)
	stack.Size = UDim2.fromOffset(spec.w, 0)

	local queue: { { text: string, tone: string? } } = {}
	local live: { Live } = {} -- newest first
	local pumping = false
	local pump: () -> ()

	local function restack()
		local y = 0
		for _, t in live do
			Core.tween(t.holder, Core.SLIDE, { Position = UDim2.fromOffset(0, y) })
			y += t.height + spec.gap
		end
	end

	local function textWidth(hasIcon: boolean): number
		return spec.w - padX * 2 - (if hasIcon then iconSize + padX * 0.6 else 0)
	end

	-- How tall the note is once its words wrap (yields while the font loads).
	local function heightFor(text: string, hasIcon: boolean): number
		local params = Instance.new("GetTextBoundsParams")
		params.Text = text
		params.Font = Glass.F.body
		params.Size = textSize
		params.Width = textWidth(hasIcon)
		local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
		if not ok then
			warn(`[Toasts] couldn't measure a toast, showing one line: {bounds}`)
			return spec.h
		end
		local lines = math.min(MAX_LINES, math.max(1, math.round(bounds.Y / textSize)))
		return math.max(spec.h, math.ceil(lines * textSize * 1.2 + padX * 1.2))
	end

	local function show(text: string, tone: string?)
		local style = if tone then TONE[tone] else nil
		local height = heightFor(text, style ~= nil)
		-- Built unparented and shown once whole, so a toast that fails leaves nothing behind.
		local holder = Core.frame(nil, "Toast")
		holder.Size = UDim2.fromOffset(spec.w, height)
		holder.Position = UDim2.fromOffset(0, 0)
		local card = Core.frame(holder, "Card")
		card.Size = UDim2.fromScale(1, 1)
		card.Position = UDim2.fromOffset(spec.slide, 0)
		local plate = Core.plate(card, "Plate", { radius = math.min(14, height * 0.34), glass = 0.62 })
		plate.root.Size = UDim2.fromScale(1, 1)
		plate.setLook(if style then style.look else "idle")
		local left = padX
		if style then
			local icon = Core.icon(card, style.icon, iconSize, style.colour, 3)
			icon.AnchorPoint = Vector2.new(0, 0.5)
			icon.Position = UDim2.new(0, padX, 0.5, 0)
			left += iconSize + padX * 0.6
		end
		local words = Core.text(card, "Text", {
			font = Glass.F.body,
			size = textSize,
			colour = C.text,
			alignX = Enum.TextXAlignment.Left,
			shadow = 0.6,
			z = 3,
		})
		words.label.Position = UDim2.fromOffset(left, 0)
		words.label.Size = UDim2.new(1, -left - padX, 1, 0)
		words.label.TextWrapped = true
		words.label.TextTruncate = Enum.TextTruncate.AtEnd
		words.set(text)

		local fader = Core.fader(card)
		fader.set(0)
		holder.Parent = stack
		local entry: Live = { holder = holder, height = height }
		table.insert(live, 1, entry)
		restack()
		local fadeIn = Instance.new("NumberValue")
		fadeIn.Changed:Connect(function(v: number)
			fader.set(v)
		end)
		Core.tween(fadeIn, TweenInfo.new(T.toastIn), { Value = 1 })
		Core.tween(card, TweenInfo.new(T.toastIn, Enum.EasingStyle.Quint), { Position = UDim2.fromOffset(0, 0) })

		task.delay(T.toastLife, function()
			Core.tween(fadeIn, TweenInfo.new(T.toastFade), { Value = 0 })
			task.wait(T.toastFade)
			local at = table.find(live, entry)
			if at then
				table.remove(live, at)
			end
			holder:Destroy()
			fadeIn:Destroy()
			restack()
			pump()
		end)
	end

	-- One at a time, in order: measuring a toast can yield.
	function pump()
		if pumping then
			return
		end
		pumping = true
		while #live < spec.most and #queue > 0 do
			local item = table.remove(queue, 1) :: { text: string, tone: string? }
			local ok, err = pcall(show, item.text, item.tone)
			if not ok then
				warn(`[Toasts] couldn't show "{item.text}": {err}`)
			end
		end
		pumping = false
	end

	return {
		push = function(text: string, tone: string?)
			assert(tone == nil or TONE[tone], `Toasts: no tone '{tone}'`)
			table.insert(queue, { text = text, tone = tone })
			if #queue > QUEUE_MOST then
				table.remove(queue, 1)
			end
			task.spawn(pump)
		end,
	}
end

return Toasts
