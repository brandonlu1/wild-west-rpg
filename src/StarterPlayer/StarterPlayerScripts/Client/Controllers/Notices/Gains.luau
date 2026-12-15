--!strict
--[[
	Gains: XP and money where they land, as on the "Popups, restyled from
	the shell" canvas. "+380 XP" rises in gold by the XP line; "+$120" and
	"+20" pop in glass pills under the money plate where the layout has
	room (notices.purse; neither has since PC's plate went, 2026-12-14),
	else money joins the pick-up rows (Queue.gain). Gains close together
	add up on one number. They step aside with the HUD while the menu is up.
	A private part of Notices.

	  Gains.new(gui, layout) -> View
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Motion = require(ReplicatedStorage.Shared.Notices.Motion)
local Queue = require(ReplicatedStorage.Shared.Notices.Queue)
local T = require(ReplicatedStorage.Shared.Notices.Times)
local Words = require(ReplicatedStorage.Shared.Notices.Words)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Parts = require(script.Parent.Parts)
local Piece = require(script.Parent.Piece)
local View = require(script.Parent.View)

local Gains = {}

local C = Core.C

local XP_POP = 0.22
local PILL_POP = 0.18
local PILL_GLASS_A = 0.68 -- the canvas's chip: glass at 68%, a silver rim at 40%
local PILL_RIM_A = 0.4
local PILL_PAD_LEFT, PILL_PAD_RIGHT = 10, 14
local PILL_GAP = 7 -- between its icon and its number

-- The purse's pills, in the order they line up under it.
type PillSpec = { kind: Queue.GainKind, icon: string, tone: Parts.Tone, prefix: string }
local PILLS: { PillSpec } = {
	{ kind = "dollars", icon = "coin", tone = "gold", prefix = "+$" },
	{ kind = "eagles", icon = "eagle", tone = "steel", prefix = "+" },
}

type Pill = {
	spec: PillSpec,
	root: Frame,
	words: Core.Text,
	scale: UIScale,
	fader: Core.Fader,
	shownAmount: number?,
}

type Purse = { x: number, y: number, h: number, gap: number, font: number, icon: number }

local function pill(row: Frame, spec: PillSpec, purse: Purse, order: number): Pill
	local root = Core.frame(row, `Pill{spec.kind}`, 3)
	root.AutomaticSize = Enum.AutomaticSize.X
	root.Size = UDim2.fromOffset(0, purse.h)
	root.LayoutOrder = order
	root.Visible = false
	root.BackgroundColor3 = C.glass
	root.BackgroundTransparency = 1 - PILL_GLASS_A
	Core.corner(root)
	Core.stroke(root, C.silver, 1, 1 - PILL_RIM_A)
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, PILL_GAP)
	list.Parent = root
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, PILL_PAD_LEFT)
	pad.PaddingRight = UDim.new(0, PILL_PAD_RIGHT)
	pad.Parent = root
	local holder = Core.frame(root, "IconHolder", 4)
	holder.Size = UDim2.fromOffset(purse.icon, purse.icon)
	holder.LayoutOrder = 1
	Core.icon(holder, spec.icon, purse.icon, Parts.TONES[spec.tone], 4)
	local words = Parts.word(root, "Words", "value", purse.font, 2, 4)
	return { spec = spec, root = root, words = words, scale = scale, fader = Core.fader(root), shownAmount = nil }
end

function Gains.new(gui: Instance, layout: HudLayout.Layout): View.View
	local n = layout.notices
	local x = n.xpText

	local vitals = HudLayout.group(gui, layout.anchors.vitals, layout)
	vitals.Name = "XpGain"
	local xpPiece = Piece.new(vitals, "XpText", if x.centred then Vector2.new(0.5, 0.5) else Vector2.new(0, 0.5), 3)
	xpPiece.place(x.x, x.top, x.w, Parts.lineHeight("gain", x.font))
	local xpWords = Parts.text(xpPiece.root, "Words", "gain", x.font, 3)
	xpWords.label.TextXAlignment = if x.centred then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
	xpWords.label.Size = UDim2.fromScale(1, 1)
	local shownXp: number? = nil

	local pills: { Pill } = {}
	local purse = n.purse
	if purse then
		local money = HudLayout.group(gui, layout.anchors.money, layout)
		money.Name = "PurseGain"
		local row = Core.frame(money, "Pills", 3)
		row.AutomaticSize = Enum.AutomaticSize.X
		row.Position = UDim2.fromOffset(purse.x, purse.y)
		row.Size = UDim2.fromOffset(0, purse.h)
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Horizontal
		list.VerticalAlignment = Enum.VerticalAlignment.Center
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Padding = UDim.new(0, purse.gap)
		list.Parent = row
		for i, spec in PILLS do
			table.insert(pills, pill(row, spec, purse, i))
		end
	end

	local function draw(state: View.Now)
		local now = state.now
		local showing = state.hudShown and state.level ~= "off"
		local gain = state.queue.gains.xp
		if gain and showing and now - gain.at < T.xpLife then
			if shownXp ~= gain.amount then
				xpWords.set(`+{Words.money(gain.amount)} {Words.XP}`)
				shownXp = gain.amount
			end
			local age = now - gain.at
			local alpha = math.min(Motion.ease((now - gain.born) / T.xpIn), 1 - Motion.clamp01((age - T.xpLife + T.xpOut) / T.xpOut))
			xpPiece.draw(alpha, Motion.pop(age, T.pop, XP_POP), 0, -x.rise * Motion.ease((now - gain.born) / T.xpLife))
		else
			xpPiece.draw(0)
		end

		for _, p in pills do
			local g = state.queue.gains[p.spec.kind]
			local live = g ~= nil and showing and state.level == "full" and now - g.at < T.chipLife + T.chipOut
			if p.root.Visible ~= live then
				p.root.Visible = live
			end
			if g and live then
				if p.shownAmount ~= g.amount then
					p.words.set(p.spec.prefix .. Words.money(g.amount))
					p.shownAmount = g.amount
				end
				local age = now - g.at
				p.fader.set(math.min(Motion.ease((now - g.born) / T.chipIn), 1 - Motion.clamp01((age - T.chipLife) / T.chipOut)))
				p.scale.Scale = Motion.pop(age, T.pop, PILL_POP)
			end
		end
	end

	return { draw = draw }
end

return Gains
