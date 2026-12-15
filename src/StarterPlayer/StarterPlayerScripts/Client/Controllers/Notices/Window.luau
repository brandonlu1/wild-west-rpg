--!strict
--[[
	Window: the one popup that stops play, selling something worth keeping,
	as on the "Popups, restyled from the shell" canvas: the menu's window
	(solid, so the item reads) with the item's render big on its stage, its
	name and "Rarity · Kind · Level", what it does, then [Y] SELL FOR $80 and
	[N] KEEP (on a phone, one over the other and no keys). The world dims
	behind it and every other popup waits until it closes (the queue holds
	them). A private part of Notices.

	  Window.new(gui, layout, answer) -> View
	      answer(yes) is called for a tap
	  Window.Sale   what it shows (the queue's window data)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Browse = require(ReplicatedStorage.Shared.Inventory.Browse)
local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
local Motion = require(ReplicatedStorage.Shared.Notices.Motion)
local T = require(ReplicatedStorage.Shared.Notices.Times)
local Words = require(ReplicatedStorage.Shared.Notices.Words)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Parts = require(script.Parent.Parts)
local Piece = require(script.Parent.Piece)
local View = require(script.Parent.View)

local Window = {}

local C = Core.C

local OPEN_GROW = 0.05
local CLOSE_SHRINK = 0.03
local DIM_Z = 8
local WINDOW_Z = 9 -- over every other popup
local CONTENT_Z = 3 -- over the window's glass (Glass.Pane's layers)

export type Answer = (yes: boolean) -> ()
-- A sale waiting on the player: `key` is a Tables/Items key, `price` in dollars, `token` the
-- server's (sent back with the answer); a sample's answer goes nowhere.
export type Sale = { key: string, price: number, token: any, isSample: boolean }

type Fact = { icon: string?, label: string, value: string, tone: Parts.Tone? }

-- What the item does (a gun's numbers, gear's stats), at most `most`. An item with nothing to
-- measure shows what it sells for, so the row never stands empty.
local function factsOf(shown: Parts.Shown, price: number, most: number): { Fact }
	local facts: { Fact } = {}
	local def = shown.def
	if def then
		for _, fact in Browse.facts(def, def.gun and Guns[def.gun]) do
			if #facts == most then
				break
			end
			table.insert(facts, { label = fact.label, value = fact.value })
		end
	end
	if #facts == 0 then
		table.insert(facts, { icon = "coin", label = Words.YOU_GET, value = `${Words.money(price)}`, tone = "gold" })
	end
	return facts
end

function Window.new(gui: Instance, layout: HudLayout.Layout, answer: Answer): View.View
	local n = layout.notices
	local s = n.sell
	local box = s.box
	local short = layout.name == "phone"

	-- Taps on the dimmed world land here, not on the world; Modal frees the mouse (aiming
	-- locks it to the centre) while it shows.
	local dim = Instance.new("TextButton")
	dim.Name = "Dim"
	dim.Text = ""
	dim.AutoButtonColor = false
	dim.BorderSizePixel = 0
	dim.BackgroundColor3 = C.night
	dim.BackgroundTransparency = 1
	dim.Size = UDim2.fromScale(1, 1)
	dim.ZIndex = DIM_Z
	dim.Modal = true
	dim.Visible = false
	dim.Parent = gui

	local group = HudLayout.group(gui, layout.anchors.window, layout)
	group.Name = "Window"
	group.ZIndex = WINDOW_Z
	local piece = Piece.new(group, "Sell", Vector2.new(0.5, 0.5), WINDOW_Z)
	piece.place(box.x, box.y, box.w, box.h)
	local root = piece.root
	Parts.window(root, n.frame, { w = box.w, h = box.h, pad = s.pad, lineY = s.lineY, title = Words.SELL_ITEM, solid = true })
	local stage = Parts.stage(root, s.stage, CONTENT_Z)

	-- Its name, then "Rarity · Kind · Level": under the stage and centred (PC), or beside it.
	local wd = s.words
	local room = if wd.centred then wd.w - 2 * s.pad else wd.w
	local function place(label: TextLabel, y: number)
		if wd.centred then
			label.AnchorPoint = Vector2.new(0.5, 0)
			label.Position = UDim2.fromOffset(wd.x + wd.w / 2, y)
		else
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.Position = UDim2.fromOffset(wd.x, y)
		end
	end
	local name = Parts.fit(root, "Name", "name", wd.name, room, CONTENT_Z)
	place(name.label, wd.y)
	local meta = Parts.text(root, "Meta", "meta", wd.meta, CONTENT_Z)
	meta.label.Size = UDim2.fromOffset(room, Parts.lineHeight("meta", wd.meta))
	meta.label.TextTruncate = Enum.TextTruncate.AtEnd
	place(meta.label, wd.y + Parts.lineHeight("name", wd.name) + wd.gap)

	local stats: { Parts.Stat } = {}
	for i = 1, s.most do
		local stat = Parts.stat(root, s.stat, CONTENT_Z)
		stat.root.Name = `Stat{i}`
		table.insert(stats, stat)
	end
	-- `count` boxes, each as wide as `most` would make them, centred in the row.
	local function layStats(count: number)
		local a = s.stats
		local each = (a.w - (s.most - 1) * s.statGap) / s.most
		local w = count * each + (count - 1) * s.statGap
		local shown: { GuiObject } = {}
		for i, stat in stats do
			stat.root.Visible = i <= count
			if i <= count then
				table.insert(shown, stat.root)
			end
		end
		Parts.share(shown, { x = a.x + math.round((a.w - w) / 2), y = a.y, w = w, h = a.h }, s.statGap, false)
	end

	-- Sell is the wider one (PC) or the taller one on top (phone).
	local b = s.buttons
	local row = Core.frame(root, "Buttons", CONTENT_Z)
	row.Position = UDim2.fromOffset(b.x, b.y)
	row.Size = UDim2.fromOffset(b.w, b.h)
	local yesSize, keepSize, keepAt
	if s.stacked then
		yesSize = Vector2.new(b.w, s.yesH)
		keepSize = Vector2.new(b.w, b.h - s.yesH - s.buttonGap)
		keepAt = Vector2.new(0, s.yesH + s.buttonGap)
	else
		local yesW = math.round((b.w - s.buttonGap) * s.yesShare)
		yesSize = Vector2.new(yesW, b.h)
		keepSize = Vector2.new(b.w - s.buttonGap - yesW, b.h)
		keepAt = Vector2.new(yesW + s.buttonGap, 0)
	end
	local sell = Core.button(row, "", "primary", yesSize, 1, { key = if s.keys then "Y" else nil, textSize = s.buttonText })
	local keep = Core.button(row, string.upper(Words.KEEP), "secondary", keepSize, 2, {
		key = if s.keys then "N" else nil,
		textSize = s.buttonText,
	})
	keep.root.Position = UDim2.fromOffset(keepAt.X, keepAt.Y)
	sell.button.Activated:Connect(function()
		answer(true)
	end)
	keep.button.Activated:Connect(function()
		answer(false)
	end)

	local function fill(sale: Sale)
		local shown = Parts.item(sale.key)
		local facts = factsOf(shown, sale.price, s.most)
		local line = { shown.rarity, shown.kind }
		local level = shown.def and shown.def.level
		if level then
			table.insert(line, Words.itemLevel(level, short))
		end
		piece.restyle(function()
			stage.show(shown)
			name.set(shown.name)
			meta.set(table.concat(line, Words.SEP))
			meta.label.TextColor3 = shown.colour
			layStats(#facts)
			for i, fact in facts do
				stats[i].set(fact.icon, fact.label, fact.value, fact.tone)
			end
			sell.label.Text = string.upper(Words.sellFor(sale.price))
		end)
	end

	local shownAt: number? = nil
	local function draw(state: View.Now)
		local w = state.queue.window
		local now = state.now
		local alpha, scale = 0, 1
		if w then
			if shownAt ~= w.at then
				fill(w.data :: Sale)
				shownAt = w.at
			end
			if w.closedAt == nil then
				local k = Motion.ease((now - w.at) / T.windowIn)
				alpha, scale = k, 1 - OPEN_GROW * (1 - k)
			else
				local k = Motion.clamp01((now - w.closedAt) / T.windowOut)
				alpha, scale = 1 - k, 1 - CLOSE_SHRINK * k
			end
		end
		dim.Visible = alpha > 0
		dim.BackgroundTransparency = 1 - alpha * n.dim
		-- Closing, the buttons stop answering at once.
		local open = w ~= nil and w.closedAt == nil
		sell.button.Interactable = open
		keep.button.Interactable = open
		piece.draw(alpha, scale)
	end

	return { draw = draw }
end

return Window
