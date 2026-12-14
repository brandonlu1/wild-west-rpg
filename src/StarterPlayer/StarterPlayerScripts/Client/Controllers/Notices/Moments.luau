--!strict
--[[
	Moments: a level up, a skill up, a quest done, a place found, a new
	find. One at a time in the middle, as the menu's window at popup size,
	in one of Shared/Notices/Words' looks (HudLayout notices.moments):
	  banner   a gold kicker over a big title, the window's line, then the
	           rewards in the inventory's stat boxes (or a line); with
	           neither, a short window with no line
	  reward   the same with "Rewards" over the rewards and the reward
	           item's render in a tile beside them
	  find     the item's render on the stage, its name, rarity and kind
	The rewards come in one after another once the window is in. In a
	fight, or with the HUD quiet, a moment is one plate line instead
	(compact). A private part of Notices.

	  Moments.new(gui, layout) -> View
	A moment's data is a Words Moment, checked (Words.check) before it is queued.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Motion = require(ReplicatedStorage.Shared.Notices.Motion)
local T = require(ReplicatedStorage.Shared.Notices.Times)
local Words = require(ReplicatedStorage.Shared.Notices.Words)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Tile = require(UiFolder.Glass.Tile)
local Parts = require(script.Parent.Parts)
local Piece = require(script.Parent.Piece)
local View = require(script.Parent.View)

local Moments = {}

local OPEN_GROW = 0.06 -- the window settles from this much bigger
local RISE = 10 -- px it rises as it goes
local REWARD_RISE = 6 -- px a reward rises as it comes in
local COMPACT_DROP = 6
local COMPACT_EDGE = 4
local COMPACT_LINE_GAP = 4 -- a phone's line: between the title and the rewards under it
local COMPACT_SUB_MOST = 0.5 -- of the line's widest, for the rewards' words (PC)
local COMPACT_TITLE_LEAST = 0.75 -- a long title shrinks this far, then cuts off
local Z = 3 -- content, over the window's glass (Glass.Pane draws at 1 and 2)

-- A reward's stat box, in a slot the row places; it fades and rises on its own.
type RewardBox = { slot: Frame, stat: Parts.Stat, fader: Core.Fader }

-- The compact line's words measured at full size.
type CompactWidths = { kicker: number, title: number, sub: number }

type Card = {
	piece: Piece.Piece,
	fill: (m: Words.Moment) -> { RewardBox }, -- the boxes this moment shows, in the order they come in
}

-- The words a moment's rewards say on one line: "Max health +15 · Skill point +1".
local function rewardWords(m: Words.Moment): string
	local out = {}
	for i, r in m.rewards or {} do
		if i > Words.MOST_REWARDS then
			break
		end
		table.insert(out, `{r.label} {r.value}`)
	end
	return table.concat(out, Words.SEP)
end

function Moments.new(gui: Instance, layout: HudLayout.Layout): View.View
	local n = layout.notices
	local looks = n.moments
	local group = HudLayout.group(gui, layout.anchors.moments, layout)
	group.Name = "Moments"

	-- The menu's window at a look's size; the rewards' holder fades on its own (Piece `own`).
	local function window(name: string, spec: HudLayout.MomentLayout, h: number, lineY: number?): (Piece.Piece, Frame)
		local holder = Core.frame(nil, "Rewards", Z)
		holder.Size = UDim2.fromScale(1, 1)
		local piece = Piece.new(group, name, Vector2.new(0.5, 0.5), 4, holder)
		local b = spec.box
		piece.place(b.x, b.y, b.w, h)
		Parts.window(piece.root, n.frame, { w = b.w, h = h, pad = spec.pad, lineY = lineY, solid = spec.solid })
		holder.Parent = piece.root
		return piece, holder
	end

	local function centred(parent: Instance, name: string, style: Parts.Style, line: { y: number, size: number }, w: number): Core.Text
		local t = Parts.text(parent, name, style, line.size, Z)
		t.label.Position = UDim2.fromOffset(0, line.y)
		t.label.Size = UDim2.fromOffset(w, Parts.lineHeight(style, line.size))
		return t
	end

	local function fitted(parent: Instance, name: string, style: Parts.Style, line: { y: number, size: number }, spec: HudLayout.MomentLayout): Parts.Fit
		local w = spec.box.w
		local f = Parts.fit(parent, name, style, line.size, w - 2 * spec.pad, Z)
		f.label.AnchorPoint = Vector2.new(0.5, 0)
		f.label.Position = UDim2.fromOffset(w / 2, line.y)
		return f
	end

	local function rewardBoxes(holder: Frame, spec: HudLayout.MomentLayout): { RewardBox }
		local boxes: { RewardBox } = {}
		for i = 1, Words.MOST_REWARDS do
			local slot = Core.frame(holder, `Slot{i}`, Z)
			slot.Visible = false
			local stat = Parts.stat(slot, spec.stat, Z)
			stat.root.Size = UDim2.fromScale(1, 1)
			table.insert(boxes, { slot = slot, stat = stat, fader = Core.fader(stat.root) })
		end
		return boxes
	end

	-- Fills the first boxes with the rewards, places them across `area` and hides the rest.
	local function showRewards(boxes: { RewardBox }, m: Words.Moment, spec: HudLayout.MomentLayout, area: HudLayout.Box, vertical: boolean): { RewardBox }
		local used: { RewardBox } = {}
		local slots: { GuiObject } = {}
		local rewards = m.rewards or {}
		for i, box in boxes do
			local r = rewards[i]
			box.slot.Visible = r ~= nil
			if r then
				-- Without words a reward keeps its icon; one without an icon (XP) keeps its label.
				local label = if spec.words or r.icon == nil then r.label else nil
				box.stat.set(r.icon, label, r.value, r.tone)
				table.insert(used, box)
				table.insert(slots, box.slot)
			end
		end
		Parts.share(slots, area, spec.gap, vertical)
		return used
	end

	-- banner -----------------------------------------------------------------------
	local function bannerCard(spec: HudLayout.MomentLayout): Card
		local rewardsArea = assert(spec.rewards, "HudLayout: a banner look needs its rewards row")
		local subSize = assert(spec.sub, "HudLayout: a banner look needs its sub size")
		local piece, holder = window("Banner", spec, spec.box.h, spec.lineY)
		local kicker = centred(piece.root, "Kicker", "kicker", spec.kicker, spec.box.w)
		local title = fitted(piece.root, "Title", "big", spec.title, spec)
		local boxes = rewardBoxes(holder, spec)
		local sub = Parts.text(piece.root, "Sub", "sub", subSize, Z)
		sub.label.AnchorPoint = Vector2.new(0, 0.5)
		sub.label.Position = UDim2.fromOffset(spec.pad, rewardsArea.y + rewardsArea.h / 2)
		sub.label.Size = UDim2.fromOffset(spec.box.w - 2 * spec.pad, Parts.lineHeight("sub", subSize))
		sub.label.TextTruncate = Enum.TextTruncate.AtEnd
		return {
			piece = piece,
			fill = function(m: Words.Moment)
				kicker.set(m.kicker)
				title.set(m.title)
				local used = showRewards(boxes, m, spec, rewardsArea, false)
				sub.label.Visible = #used == 0
				sub.set(m.sub or "")
				return used
			end,
		}
	end

	-- A banner with nothing under its title: the window ends under it, with no line.
	local function bareCard(spec: HudLayout.MomentLayout): Card
		local h = spec.title.y + Parts.lineHeight("big", spec.title.size) + spec.kicker.y
		local piece = window("Bare", spec, h, nil)
		local kicker = centred(piece.root, "Kicker", "kicker", spec.kicker, spec.box.w)
		local title = fitted(piece.root, "Title", "big", spec.title, spec)
		return {
			piece = piece,
			fill = function(m: Words.Moment)
				kicker.set(m.kicker)
				title.set(m.title)
				return {}
			end,
		}
	end

	-- reward -----------------------------------------------------------------------
	local function rewardCard(spec: HudLayout.MomentLayout): Card
		local area = assert(spec.rewards, "HudLayout: a reward look needs its rewards row")
		local tileSpec = assert(spec.tile, "HudLayout: a reward look needs its tile")
		local piece, holder = window("Reward", spec, spec.box.h, spec.lineY)
		local kicker = centred(piece.root, "Kicker", "kicker", spec.kicker, spec.box.w)
		local title = fitted(piece.root, "Title", "big", spec.title, spec)
		local labelLine = spec.label
		local label = if labelLine then centred(piece.root, "Label", "label", labelLine, spec.box.w) else nil
		local tileW = math.round((area.w - tileSpec.gap) * tileSpec.share)
		local tile = Tile.new(piece.root, area.h, tileSpec.radius)
		tile.root.Size = UDim2.fromOffset(tileW, area.h)
		tile.root.ZIndex = Z
		local column: HudLayout.Box = {
			x = area.x + tileW + tileSpec.gap,
			y = area.y,
			w = area.w - tileW - tileSpec.gap,
			h = area.h,
		}
		local boxes = rewardBoxes(holder, spec)
		return {
			piece = piece,
			fill = function(m: Words.Moment)
				kicker.set(m.kicker)
				title.set(m.title)
				if label then
					label.set(m.label or Words.REWARDS)
				end
				local shown = Parts.item(m.item :: string)
				piece.restyle(function()
					tile.set({
						kind = "item",
						art = shown.art,
						icon = shown.icon,
						inset = tileSpec.inset,
						rarity = shown.colour,
						still = true,
					})
				end)
				local used = showRewards(boxes, m, spec, column, true)
				-- An item alone sits in the middle of the row.
				local tileX = if #used > 0 then area.x else area.x + (area.w - tileW) / 2
				tile.root.Position = UDim2.fromOffset(tileX + tileW / 2, area.y + area.h / 2)
				return used
			end,
		}
	end

	-- find -------------------------------------------------------------------------
	local function findCard(spec: HudLayout.MomentLayout): Card
		local w = spec.box.w
		local piece = window("Find", spec, spec.box.h, spec.lineY)
		local kicker = centred(piece.root, "Kicker", "kicker", spec.kicker, w)
		local stage = Parts.stage(piece.root, assert(spec.stage, "HudLayout: a find look needs its stage"), Z)
		local name = fitted(piece.root, "Name", "name", spec.title, spec)
		local meta = centred(piece.root, "Meta", "meta", assert(spec.meta, "HudLayout: a find look needs its meta line"), w)
		local hint = spec.hint
		if hint then
			if hint.key then
				local row = Parts.hint(piece.root, hint.size, Words.IN_YOUR_BAG, hint.key, false, Z)
				row.AnchorPoint = Vector2.new(0.5, 0)
				row.Position = UDim2.fromOffset(w / 2, hint.y)
			else
				centred(piece.root, "Hint", "sub", hint, w).set(Words.IN_YOUR_BAG)
			end
		end
		return {
			piece = piece,
			fill = function(m: Words.Moment)
				local shown = Parts.item(m.item :: string)
				kicker.set(m.kicker)
				stage.show(shown)
				name.set(m.title)
				piece.restyle(function()
					meta.label.TextColor3 = shown.colour
				end)
				meta.set(shown.rarity .. Words.SEP .. shown.kind)
				return {}
			end,
		}
	end

	local cards: { [string]: Card } = {
		banner = bannerCard(looks.banner),
		bare = bareCard(looks.banner),
		reward = rewardCard(looks.reward),
		find = findCard(looks.find),
	}

	-- The compact line -----------------------------------------------------------------
	-- Laid out from its words' measured widths: an automatic size would take in the plate's
	-- glow, which hangs outside it, and stretch the line to the screen's edge.
	local c = n.compact
	local compact = Piece.new(group, "Compact", if c.fit then Vector2.new(0.5, 0) else Vector2.new(0, 0), 4)
	local plate = Core.plate(compact.root, "Plate", { radius = c.radius, edge = COMPACT_EDGE, z = 4 })
	plate.root.Size = UDim2.fromScale(1, 1)
	local head = Core.frame(compact.root, "Head", 5)
	local headH = Parts.lineHeight("big", c.title)
	local subH = Parts.lineHeight("sub", c.sub)
	local headList = Instance.new("UIListLayout")
	headList.FillDirection = Enum.FillDirection.Horizontal
	headList.VerticalAlignment = Enum.VerticalAlignment.Center
	headList.SortOrder = Enum.SortOrder.LayoutOrder
	headList.Padding = UDim.new(0, c.gap)
	headList.Parent = head
	local cKicker = Parts.word(head, "Kicker", "kicker", c.kicker, 1, 5)
	local cTitle = Parts.word(head, "Title", "big", c.title, 2, 5)
	cTitle.label.TextTruncate = Enum.TextTruncate.AtEnd
	local cSub: Core.Text
	if c.fit then
		-- One line as wide as its words, centred on the box: kicker, title, then the rewards.
		head.Size = UDim2.fromScale(1, 1)
		headList.HorizontalAlignment = Enum.HorizontalAlignment.Center
		cSub = Parts.word(head, "Sub", "sub", c.sub, 3, 5)
		cSub.label.TextTruncate = Enum.TextTruncate.AtEnd
	else
		-- The box itself: the kicker and title, the rewards under them.
		compact.place(c.box.x, c.box.y, c.box.w, c.box.h)
		head.Size = UDim2.fromOffset(c.box.w - 2 * c.pad, headH)
		cSub = Parts.text(compact.root, "Sub", "sub", c.sub, 5)
		cSub.label.TextXAlignment = Enum.TextXAlignment.Left
		cSub.label.TextTruncate = Enum.TextTruncate.AtEnd
		cSub.label.Size = UDim2.fromOffset(c.box.w - 2 * c.pad, subH)
	end

	-- A word `w` px wide (cut off past it), or as wide as its words when nil.
	local function widen(word: Core.Text, w: number?)
		word.label.AutomaticSize = if w then Enum.AutomaticSize.None else Enum.AutomaticSize.X
		word.label.Size = UDim2.fromOffset(if w then math.ceil(w) else 0, word.label.Size.Y.Offset)
	end

	-- Sizes the words from their widths at full size: the title shrinks into what the kicker
	-- and rewards leave it. Without widths (they couldn't be measured) each word takes its own
	-- and a PC line the whole box.
	local function arrange(title: string, hasSub: boolean, widths: CompactWidths?)
		if widths == nil then
			widen(cKicker, nil)
			widen(cTitle, nil)
			if c.fit then
				widen(cSub, nil)
				compact.place(c.box.x, c.box.y, c.box.w, c.box.h)
			end
			return
		end
		local kickerW = math.ceil(widths.kicker)
		local subW = if c.fit and hasSub then math.min(math.ceil(widths.sub), math.round(c.box.w * COMPACT_SUB_MOST)) else 0
		local around = kickerW + c.gap + 2 * c.pad + (if subW > 0 then c.gap + subW else 0)
		local room = math.max(c.box.w - around, 0)
		local fits = Parts.shrunk(c.title, widths.title, room, COMPACT_TITLE_LEAST)
		Parts.show(cTitle.label, "big", title, fits)
		local titleW = if fits < c.title then room else math.ceil(widths.title)
		widen(cKicker, kickerW)
		widen(cTitle, titleW)
		if c.fit then
			widen(cSub, subW)
			local lineW = around + titleW
			compact.place(c.box.x + math.floor((c.box.w - lineW) / 2), c.box.y, lineW, c.box.h)
		end
	end

	local compactFor: number? = nil -- the moment the line shows
	local compactReady = false -- its words are measured and laid out
	local compactFrom: number? = nil -- when it began to fade in

	local function fillCompact(id: number, m: Words.Moment)
		compactFor, compactReady, compactFrom = id, false, nil
		cKicker.set(m.kicker)
		Parts.show(cTitle.label, "big", m.title, c.title)
		local words = rewardWords(m)
		cSub.set(words)
		local hasSub = words ~= ""
		cSub.label.Visible = hasSub
		if not c.fit then
			local top = math.floor(if hasSub then (c.box.h - headH - COMPACT_LINE_GAP - subH) / 2 else (c.box.h - headH) / 2)
			head.Position = UDim2.fromOffset(c.pad, top)
			cSub.label.Position = UDim2.fromOffset(c.pad, top + headH + COMPACT_LINE_GAP)
		end
		task.spawn(function()
			local kickerW = Parts.measure(cKicker.label, c.kicker)
			local titleW = Parts.measure(cTitle.label, c.title)
			local subW = if c.fit and hasSub then Parts.measure(cSub.label, c.sub) else 0
			-- A newer moment owns the line now.
			if compactFor ~= id then
				return
			end
			local widths: CompactWidths? = nil
			if kickerW and titleW and subW then
				widths = { kicker = kickerW, title = titleW, sub = subW }
			end
			arrange(m.title, hasSub, widths)
			compactReady = true
		end)
	end

	-- Drawing ----------------------------------------------------------------------------
	local shownId: number? = nil
	local card: Card? = nil
	local rewardsIn: { RewardBox } = {}

	local function hideAll()
		for _, each in cards do
			each.piece.draw(0)
		end
		compact.draw(0)
		compactFor, compactReady, compactFrom = nil, false, nil
	end

	local function drawCard(shown: Card, age: number)
		local alpha = Motion.moment(age)
		local grow = OPEN_GROW * (1 - Motion.ease(age / T.momentIn))
		local rise = -RISE * Motion.clamp01((age - T.momentIn - T.momentHold) / T.momentOut)
		shown.piece.draw(alpha, 1 + grow, 0, rise)
		for i, box in rewardsIn do
			local k = Motion.ease((age - T.momentIn - (i - 1) * T.chipStep) / T.chipIn)
			box.fader.set(alpha * k)
			box.stat.root.Position = UDim2.fromOffset(0, (1 - k) * REWARD_RISE)
		end
	end

	-- It fades in once laid out and leaves on the queue's time, so measuring never cuts its end.
	local function drawCompact(now: number, age: number)
		if compactReady and compactFrom == nil then
			compactFrom = now
		end
		local from = compactFrom
		if from == nil then
			compact.draw(0)
			return
		end
		local inT = Motion.ease((now - from) / T.compactIn)
		local alpha = math.min(Motion.life(age, T.compactIn, T.compactHold, T.compactOut), inT)
		compact.draw(alpha, 1, 0, (1 - inT) * -COMPACT_DROP)
	end

	local function pick(m: Words.Moment): Card
		if m.look == "banner" and #(m.rewards or {}) == 0 and (m.sub == nil or m.sub == "") then
			return cards.bare
		end
		return cards[m.look]
	end

	local function draw(state: View.Now)
		local now = state.now
		local m = state.queue:currentMoment(now)
		if m == nil then
			if shownId ~= nil then
				hideAll()
				shownId, card = nil, nil
			end
			return
		end
		local data = m.data :: Words.Moment
		if shownId ~= m.id then
			hideAll()
			shownId = m.id
			if m.compact then
				card = nil
				fillCompact(m.id, data)
			else
				local chosen = pick(data)
				card = chosen
				rewardsIn = chosen.fill(data)
			end
		end
		local age = now - (m.start :: number)
		local shown = card
		if shown then
			drawCard(shown, age)
		else
			drawCompact(now, age)
		end
	end

	return { draw = draw }
end

return Moments
