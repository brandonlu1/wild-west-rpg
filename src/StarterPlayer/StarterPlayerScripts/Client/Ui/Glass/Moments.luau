--!strict
--[[
	Glass.Moments: the boss bar and the title card, placed by HudLayout. Use
	them through Ui.Glass.

	  Glass.bossBar(gui, { title }) -> { root, set(value, max) }
	      top middle (on phones it takes the compass's place: Hud hides the
	      compass while Glass.bossBarShowing()). Show and hide with
	      root.Visible; destroy root when the fight ends.
	  Glass.titleCard(gui, { text, sub?, tone? }) -> { root, play(seconds) }
	      a big gold title (tone "boss": silver) over an ink wash; play() pops
	      it in, holds and fades it out without yielding, then hides root.
]]

local RunService = game:GetService("RunService")

local Bars = require(script.Parent.Bars)
local Core = require(script.Parent.Core)
local HudLayout = require(script.Parent.Parent.HudLayout)

local Moments = {}

local C = Core.C
local F = Core.F
local T = Core.T

local BOSS_FILL = Core.stops({ { 0, "ff7468" }, { 0.5, "c83a33" }, { 1, "86201f" } })
local TRAIL = Core.stops({ { 0, "fff7e2" }, { 1, "f4dca2" } })
local GOLD_TITLE = Core.stops({ { 0, "fff7de" }, { 0.38, "f7e2a6" }, { 0.7, "e2b65e" }, { 1, "b98a3c" } })
local BOSS_TITLE = Core.stops({ { 0, "ffffff" }, { 0.45, "eef0f3" }, { 1, "a9aeb6" } })
local PHASE_TEXT = Color3.fromHex("e8dcd6")
local PHASES = { "I", "II", "III" }
local INK_A = 0.55 -- the ink wash's peak (the atlas ink is drawn at full strength)
local PIP = 7
local PIP_GAP = 6
local NAME_STAR_GAP = 12
local DROP = 10 -- px the bar and the card slide as they come and go

-- Boss bars on screen now, so Hud can clear room for one on phones.
local bars: { [Frame]: true } = {}

function Moments.bossBarShowing(): boolean
	for root in bars do
		if root.Visible and root.Parent ~= nil then
			return true
		end
	end
	return false
end

local function inkWash(parent: Instance, z: number): ImageLabel
	local ink = Core.atlasImage(parent, "Ink", Core.Art.ink, z)
	ink.ImageColor3 = C.night
	ink.ImageTransparency = 1 - INK_A
	return ink
end

export type BossBar = { root: Frame, set: (value: number, max: number) -> () }

function Moments.bossBar(gui: Instance, spec: { title: string }): BossBar
	local layout = HudLayout.current()
	local phone = layout.name == "phone"
	local b = layout.boss
	local nameSize = layout.text.bossName
	local group = HudLayout.group(gui, "top", layout)
	group.Name = "BossBar"

	local row = Core.frame(group, "Name", 2)
	row.Position = UDim2.fromOffset(b.x, b.y - nameSize - layout.bossGap)
	row.Size = UDim2.fromOffset(b.w, nameSize)
	local ink = inkWash(row, 1)
	if phone then
		ink.Position = UDim2.fromScale(-0.08, -0.9)
		ink.Size = UDim2.fromScale(0.78, 2.8)
	else
		ink.Position = UDim2.fromScale(0.22, -0.9)
		ink.Size = UDim2.fromScale(0.56, 2.8)
	end
	local line = Core.frame(row, "Line", 2)
	line.Size = UDim2.fromScale(1, 1)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = if phone then Enum.HorizontalAlignment.Left else Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, NAME_STAR_GAP)
	list.Parent = line
	local name = Core.text(line, "Title", { font = F.display, size = nameSize, colour = C.parchment, tracking = 0.14, caps = true, shadow = 0.4, z = 3 })
	name.label.AutomaticSize = Enum.AutomaticSize.X
	name.label.Size = UDim2.fromOffset(0, nameSize)
	name.label.LayoutOrder = 2
	name.set(spec.title)
	if not phone then
		for i = 1, 2 do
			local holder = Core.frame(line, "Star", 3)
			holder.LayoutOrder = if i == 1 then 1 else 3
			holder.Size = UDim2.fromOffset(nameSize * 0.7, nameSize)
			local star = Core.sprite(holder, "star", nameSize * 0.8, C.warn, 3)
			star.Position = UDim2.fromScale(0.5, 0.5)
		end
	end

	local bar = Bars.tube(group, "Bar", { height = b.h, fill = BOSS_FILL, trail = TRAIL, notches = { 1 / 3, 2 / 3 }, z = 2 })
	bar.root.Position = UDim2.fromOffset(b.x, b.y)
	bar.root.Size = UDim2.fromOffset(b.w, b.h)

	local fader = Core.fader(group)

	-- The phase pips, made after the fader's snapshot: they repaint themselves.
	local pips: { Frame } = {}
	local phaseLabel: Core.Text? = nil
	if not phone then
		local phaseRow = Core.frame(row, "Phase", 3)
		phaseRow.AnchorPoint = Vector2.new(1, 0)
		phaseRow.Position = UDim2.fromScale(1, 0)
		phaseRow.AutomaticSize = Enum.AutomaticSize.X
		phaseRow.Size = UDim2.fromOffset(0, nameSize)
		local phaseList = Instance.new("UIListLayout")
		phaseList.FillDirection = Enum.FillDirection.Horizontal
		phaseList.VerticalAlignment = Enum.VerticalAlignment.Center
		phaseList.SortOrder = Enum.SortOrder.LayoutOrder
		phaseList.Padding = UDim.new(0, PIP_GAP)
		phaseList.Parent = phaseRow
		local label = Core.text(phaseRow, "Label", { font = F.semibold, size = layout.text.bossPhase, colour = PHASE_TEXT, shadow = 0.4, z = 3 })
		label.label.AutomaticSize = Enum.AutomaticSize.X
		label.label.Size = UDim2.fromOffset(0, nameSize)
		phaseLabel = label
		for i = 1, 3 do
			local holder = Core.frame(phaseRow, "Pip", 3)
			holder.LayoutOrder = i + 1
			holder.Size = UDim2.fromOffset(PIP + 3, PIP + 3)
			local pip = Core.frame(holder, "Diamond", 3)
			pip.AnchorPoint = Vector2.new(0.5, 0.5)
			pip.Position = UDim2.fromScale(0.5, 0.5)
			pip.Size = UDim2.fromOffset(PIP, PIP)
			pip.Rotation = 45
			pip.BackgroundColor3 = C.warn
			Core.stroke(pip, C.white, 1, 0.4)
			table.insert(pips, pip)
		end
	end

	local phase = 1
	local alpha = 1
	local function paintPhase()
		local label = phaseLabel
		if label then
			label.set(`Phase {PHASES[phase]}`)
			label.label.TextTransparency = 1 - alpha
		end
		for i, pip in pips do
			local on = i <= phase
			pip.BackgroundTransparency = if on then 1 - alpha else 1
			local stroke = pip:FindFirstChildOfClass("UIStroke") :: UIStroke
			stroke.Color = if on then C.warn else C.white
			stroke.Transparency = 1 - alpha * (if on then 1 else 0.6)
		end
	end

	local shownAt: number? = nil
	local function onVisible()
		if group.Visible then
			shownAt = os.clock()
		end
	end
	group:GetPropertyChangedSignal("Visible"):Connect(onVisible)

	local stepper = RunService.RenderStepped:Connect(function()
		if not group.Visible then
			return
		end
		local now = os.clock()
		local since = if shownAt then now - shownAt else math.huge
		if since < T.bossIn + 0.05 then
			local k = Core.easeOut(since / T.bossIn)
			alpha = k
			fader.set(k)
			group.Position = UDim2.new(0.5, 0, 0, -DROP * (1 - k))
			paintPhase()
		end
		bar.step(now)
	end)
	bars[group] = true
	group.Destroying:Connect(function()
		stepper:Disconnect()
		bars[group] = nil
	end)

	onVisible()
	paintPhase()

	local function set(value: number, max: number)
		local share = if max > 0 then math.clamp(value / max, 0, 1) else 0
		bar.set(share, os.clock())
		local now = if share > 2 / 3 then 1 elseif share > 1 / 3 then 2 else 3
		if now ~= phase then
			phase = now
			paintPhase()
		end
	end

	return { root = group, set = set }
end

export type TitleCard = { root: Frame, play: (seconds: number) -> () }

function Moments.titleCard(gui: Instance, spec: { text: string, sub: string?, tone: string? }): TitleCard
	local layout = HudLayout.current()
	local t = layout.title
	local size = t.size
	local subSize = layout.text.titleSub
	local group = HudLayout.group(gui, "top", layout)
	group.Name = "TitleCard"
	group.Visible = false

	-- The card pivots on the title's middle, so its pop-in scales in place.
	local cardW, cardH = size * 11, size * 1.6 + subSize * 1.6
	local card = Core.frame(group, "Card", 2)
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.fromOffset(t.x, t.y - size)
	card.Size = UDim2.fromOffset(cardW, cardH)
	local pop = Instance.new("UIScale")
	pop.Parent = card

	local ink = inkWash(card, 1)
	ink.Position = UDim2.fromOffset(-0.04 * cardW, -0.34 * size)
	ink.Size = UDim2.fromOffset(1.08 * cardW, size * 1.74 + subSize * 1.4)

	local title = Core.text(card, "Title", { font = F.display, size = size, colour = C.white, tracking = 0.08, caps = true, shadow = 0.5, z = 3 })
	title.label.Size = UDim2.fromOffset(cardW, size)
	title.set(spec.text)
	Core.gradient(title.label, if spec.tone == "boss" then BOSS_TITLE else GOLD_TITLE, nil, 90)

	local ruleY = size * 1.18
	local rule = Core.rule(card, "Rule", 1.5, size * 0.22, size * 0.22, 3)
	rule.root.AnchorPoint = Vector2.new(0.5, 0.5)
	rule.root.Position = UDim2.fromOffset(cardW / 2, ruleY)
	rule.layout(size * 6)

	if spec.sub and spec.sub ~= "" then
		local sub = Core.text(card, "Sub", { font = F.body, size = subSize, colour = C.sub, shadow = 0.5, z = 3 })
		sub.label.Position = UDim2.fromOffset(0, ruleY + subSize * 0.6)
		sub.label.Size = UDim2.fromOffset(cardW, subSize * 1.3)
		sub.set(spec.sub)
	end

	local fader = Core.fader(card)
	local playing: RBXScriptConnection? = nil

	local function play(seconds: number)
		if playing then
			playing:Disconnect()
		end
		local hold = math.max(0, seconds - T.titleIn - T.titleOut)
		local started = os.clock()
		group.Visible = true
		playing = RunService.RenderStepped:Connect(function()
			local age = os.clock() - started
			local alpha, scale, rise = 1, 1, 0
			if age < T.titleIn then
				local k = Core.easeOut(age / T.titleIn)
				alpha, scale = k, 1.08 - 0.08 * k
			elseif age > T.titleIn + hold then
				local k = math.clamp((age - T.titleIn - hold) / T.titleOut, 0, 1)
				alpha, rise = 1 - k, -DROP * k
			end
			-- The rule draws out under the title once it has landed.
			local grow = Core.easeOut((age - 0.12) / 0.42)
			rule.layout(math.max(1, size * 6 * grow))
			fader.set(alpha)
			pop.Scale = scale
			card.Position = UDim2.fromOffset(t.x, t.y - size + rise)
			if age >= seconds then
				local connection = playing
				if connection then
					connection:Disconnect()
				end
				playing = nil
				fader.set(1)
				group.Visible = false
			end
		end)
	end

	group.Destroying:Connect(function()
		if playing then
			playing:Disconnect()
		end
	end)
	return { root = group, play = play }
end

return Moments
