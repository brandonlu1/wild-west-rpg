--!strict
--[[
	FeatsView: the lifetime achievements in two columns, with a category rail
	(a single cycling button on phones). A private part of QuestController.

	  FeatsView.draw(root, layout, feats, category, actions) -> its scroller
	  FeatsView.waiting(feats, category) -> how many can be claimed
]]

local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

export type Actions = {
	category: (key: string) -> (),
	claim: (feat: string) -> (),
}

local CATEGORIES = {
	{ key = "all", label = "ALL" },
	{ key = "progress", label = "PROGRESS" },
	{ key = "hunting", label = "HUNTING" },
	{ key = "exploring", label = "EXPLORING" },
}
local ROMAN = { "I", "II", "III", "IV", "V", "VI" }
local COLUMNS = 2
local CARD_GAP = 8
local RAIL_ROW = 52
local ROW_PAD = 3

local FeatsView = {}

function FeatsView.waiting(feats: { any }, category: string): number
	local n = 0
	for _, feat in feats do
		if feat.claimable and (category == "all" or feat.category == category) then
			n += 1
		end
	end
	return n
end

local function rank(feat: any): number
	return if feat.claimable then 0 elseif feat.complete then 2 else 1
end

-- Claimable first, finished last, the closest to done in between.
local function ordered(feats: { any }, category: string): { any }
	local out = {}
	for _, feat in feats do
		if category == "all" or feat.category == category then
			table.insert(out, feat)
		end
	end
	table.sort(out, function(a, b)
		if rank(a) ~= rank(b) then
			return rank(a) < rank(b)
		end
		local shareA, shareB = a.have / a.need, b.have / b.need
		if shareA ~= shareB then
			return shareA > shareB
		end
		return a.feat < b.feat
	end)
	return out
end

local function card(parent: Instance, layout: Layouts.Layout, feat: any, order: number, width: number, actions: Actions)
	local spec = layout.feats
	local plate = Core.plate(parent, feat.feat, { radius = if layout.phone then 10 else 14, glass = 0.32, glow = false })
	plate.root.LayoutOrder = order
	plate.setLook(if feat.claimable then "selected" else "idle")
	local root = plate.root

	local left = if layout.phone then 6 else 16
	local top = (spec.card - spec.medal) / 2 - (if layout.phone then 7 else 8)
	local medal = Core.plate(root, "Medal", { radius = spec.medal / 2, round = true, glow = false, z = 2 })
	Parts.spot(medal.root, left, top, spec.medal, spec.medal)
	Core.icon(medal.root, feat.icon, spec.medal * 0.5, if feat.complete then C.gold else C.toneLight, 3)
	Parts.text(root, ROMAN[feat.tier] or "", left, top + spec.medal + 1, spec.medal, spec.text + 3, {
		font = F.display,
		size = spec.text,
		colour = C.gold,
		alignX = Enum.TextXAlignment.Center,
	})

	local x = left + spec.medal + (if layout.phone then 8 else 16)
	local room = width - x - spec.side - 4
	local y = if layout.phone then 9 else 16
	Parts.text(root, feat.name, x, y, room, spec.name + 5, { font = F.display, size = spec.name, colour = C.title })
	y += spec.name + (if layout.phone then 7 else 10)
	Parts.text(root, feat.ask, x, y, room, spec.text + 5, { size = spec.text, colour = C.sub })
	y += spec.text + (if layout.phone then 11 else 18)
	local countWidth = if layout.phone then 48 else 80
	Parts.meter(root, x, y + 2, room - countWidth - 8, if layout.phone then 5 else 8, feat.have / feat.need, if feat.claimable then C.gold else C.steel)
	Parts.text(root, if feat.complete then "DONE" else `{feat.have} / {feat.need}`, x + room - countWidth, y - 5, countWidth, spec.text + 8, {
		font = F.semibold,
		size = spec.text,
		alignX = Enum.TextXAlignment.Right,
	})
	-- one pip a tier, lit once claimed
	for i = 1, feat.tiers do
		local pip = Core.frame(root, "Pip", 3)
		pip.BackgroundTransparency = if i <= feat.claimed then 0 else 0.75
		pip.BackgroundColor3 = if i <= feat.claimed then C.gold else C.silver
		pip.Rotation = 45
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.Position = UDim2.fromOffset(width - 14 - (feat.tiers - i) * 11, if layout.phone then 10 else 14)
		pip.Size = UDim2.fromOffset(6, 6)
	end

	local side = width - spec.side
	Parts.text(root, feat.prize, side, if layout.phone then 20 else 30, spec.side - 10, 2 * (spec.text + 3), {
		font = F.semibold,
		size = spec.text,
		colour = C.gold,
		alignX = Enum.TextXAlignment.Right,
		wrap = true,
	})
	if feat.claimable then
		local h = if layout.phone then 28 else 36
		Parts.button(root, "CLAIM", "primary", side, spec.card - h - (if layout.phone then 6 else 14), spec.side - 8, h, function()
			actions.claim(feat.feat)
		end)
	end
end

function FeatsView.draw(root: Instance, layout: Layouts.Layout, feats: { any }, category: string, actions: Actions): ScrollingFrame
	local spec = layout.feats
	local left = 0
	if spec.rail > 0 then
		for i, entry in CATEGORIES do
			local waiting = FeatsView.waiting(feats, entry.key)
			local label = if waiting > 0 then `{entry.label}  ({waiting})` else entry.label
			local kind = if entry.key == category then "primary" else "secondary"
			Parts.button(root, label, kind, 0, spec.top + (i - 1) * RAIL_ROW, spec.rail, 44, function()
				actions.category(entry.key)
			end)
		end
		left = spec.rail + layout.gap
	else
		local index = 1
		for i, entry in CATEGORIES do
			if entry.key == category then
				index = i
			end
		end
		Parts.button(root, `{CATEGORIES[index].label}  >`, "secondary", layout.w - spec.cycle, 3, spec.cycle - 2, layout.bar - 6, function()
			actions.category(CATEGORIES[index % #CATEGORIES + 1].key)
		end)
	end

	local areaWidth = layout.w - left
	local scroller = Parts.scroller(root, "Feats", left, spec.top, areaWidth, layout.h - spec.top)
	local width = math.floor((areaWidth - 2 * ROW_PAD - 6 - (COLUMNS - 1) * CARD_GAP) / COLUMNS)
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(width, spec.card)
	grid.CellPadding = UDim2.fromOffset(CARD_GAP, CARD_GAP)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = scroller
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, ROW_PAD)
	pad.PaddingBottom = UDim.new(0, ROW_PAD)
	pad.PaddingLeft = UDim.new(0, ROW_PAD)
	pad.Parent = scroller
	for i, feat in ordered(feats, category) do
		card(scroller, layout, feat, i, width, actions)
	end
	return scroller
end

return FeatsView
