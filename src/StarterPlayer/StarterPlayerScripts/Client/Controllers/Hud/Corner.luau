--!strict
--[[
	Corner: the top right of the HUD, as on the HUD canvas.

	  money   dollars and Eagles on one plate; a gain pops the number
	  menu    round-cornered buttons into the hub's tabs (Inventory, Skills,
	          Quests, Map, Settings on PC; Inventory and Settings on
	          phones), each with the key that opens it
	  quest   the tracked quest: its title, the distance to the objective
	          (from the compass) and its line with a tick box and the
	          count ("Rattlesnake skins 3/5": the box ticks at 5/5); a tap
	          opens the Quests tab

	Data, from the server's hud bits (ScreenController.claimHud):
	  "Money"         { dollars, eagles }
	  "TrackedQuest"  { title?, line }

	A private part of Hud.
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(script:FindFirstAncestor("Client").Ui.Keys)
local Kit = require(script.Parent.Kit)

local Corner = {}

local C = Core.C
local F = Core.F
local T = Core.T

-- The hub tab each menu button opens, by its layout id (also its GlassArt icon).
local MENU_TABS = {
	inventory = "Inventory",
	skills = "Skills",
	quests = "Quests",
	map = "Map",
	settings = "Settings",
}

-- Money, in the canvas's PC pixels for 20 px figures.
local MONEY_DESIGN_TEXT = 20
local MONEY_RADIUS = 16
local MONEY_EDGE = 4
local MONEY_INSET = 16
local MONEY_ICON = 23
local MONEY_GAP = 8
local MONEY_SPLIT = 130 / 240 -- the separator, across the plate
local MONEY_SPLIT_ALPHA = 0.35
local MONEY_SPLIT_INSET = 0.22 -- the separator stops this share short of top and bottom
local POP_GROW = 1.18

-- Menu buttons, for a 56 px button.
local MENU_DESIGN = 56
local MENU_RADIUS = 14
local MENU_EDGE = 4
local MENU_CAP_PER_TEXT = 20 / 11 -- the cap's height for its text size
local MENU_CAP_DROP = 11 -- px the cap hangs below the button

-- The quest card, in the canvas's PC pixels for 14 px rows.
local QUEST_DESIGN_TEXT = 14
local QUEST_RADIUS = 20
local QUEST_EDGE = 5
local QUEST_INSET = 16
local QUEST_HEAD_Y = 15
local QUEST_ICON = 18
local QUEST_ICON_GAP = 8
local QUEST_DISTANCE_Y = 17
local QUEST_DISTANCE_TEXT = 12 / 14
local QUEST_RULE_Y = 42
local QUEST_RULE_STAR = 11
local QUEST_RULE_STAR_AT = 0.12
local QUEST_ROW_Y = 54
local QUEST_ROW_STEP = 30
local QUEST_BOX = 13
local QUEST_BOX_GAP = 9
local QUEST_BOX_ALPHA = 0.7
local QUEST_TRACKING = 0.06
local DISTANCE_ROOM = 64 -- kept right of the title for "1,240 m" (the title truncates)
local COUNT_ROOM = 44 -- kept right of the line for "10/10"
local ROW_TEXT = Color3.fromHex("e6e8eb")
local COUNT_PATTERN = "^(.-)%s*(%d+)%s*/%s*(%d+)%s*$" -- "Rattlesnake skins 3/5"

export type Corner = {
	setMoney: (data: any?) -> (),
	setQuest: (data: any?) -> (),
	setDistance: (text: string?) -> (),
	setKeys: (keysFor: (tab: string?) -> (Enum.KeyCode?, Enum.KeyCode?)) -> (),
	setMode: (mode: Keys.Mode) -> (),
}

-- The money plate --------------------------------------------------------------------

type Cell = { root: Frame, set: (value: number?) -> () }

local function moneyCell(parent: Instance, name: string, icon: string, colour: Color3, x: number, k: number, textSize: number): Cell
	local root = Core.frame(parent, name, 3)
	root.Position = UDim2.new(0, x, 0, 0)
	root.Size = UDim2.fromScale(0, 1)
	local iconSize = math.round(MONEY_ICON * k)
	local i = Core.icon(root, icon, iconSize, colour, 3)
	i.Position = UDim2.new(0, iconSize / 2, 0.5, 0)
	local value = Core.text(root, "Value", { font = F.bold, size = textSize, colour = C.white, shadow = 0.5, alignX = Enum.TextXAlignment.Left, z = 3 })
	value.label.AnchorPoint = Vector2.new(0, 0.5)
	value.label.Position = UDim2.new(0, iconSize + math.round(MONEY_GAP * k), 0.5, 0)
	value.label.AutomaticSize = Enum.AutomaticSize.X
	value.label.Size = UDim2.fromOffset(0, textSize)
	-- The number grows from its left edge, as the canvas's does.
	local pop = Instance.new("UIScale")
	pop.Parent = value.label
	local shown: number? = nil
	return {
		root = root,
		set = function(amount: number?)
			root.Visible = amount ~= nil
			if amount == nil or amount == shown then
				return
			end
			local gained = shown ~= nil and amount > shown
			shown = amount
			value.set(Kit.short(amount))
			if gained then
				pop.Scale = POP_GROW
				Core.tween(pop, TweenInfo.new(T.pop, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
			end
		end,
	}
end

function Corner.new(gui: Instance, layout: HudLayout.Layout, actions: { openTab: (tab: string) -> () }): Corner
	local mode = Keys.mode()

	-- Money ---------------------------------------------------------------------------
	local moneyGroup = HudLayout.group(gui, layout.anchors.money, layout)
	moneyGroup.Name = "Money"
	local m = layout.money
	local mk = layout.text.money / MONEY_DESIGN_TEXT
	local money = Core.plate(moneyGroup, "Money", {
		radius = math.round(MONEY_RADIUS * mk),
		edge = math.max(2, math.round(MONEY_EDGE * mk)),
		z = 2,
	})
	Core.place(money.root, m.x, m.y, m.w, m.h)
	money.root.Visible = false
	local splitX = math.round(m.w * MONEY_SPLIT)
	local dollars = moneyCell(money.root, "Dollars", "coin", C.gold, math.round(MONEY_INSET * mk), mk, layout.text.money)
	local split = Core.frame(money.root, "Split", 3)
	split.BackgroundTransparency = 1 - MONEY_SPLIT_ALPHA
	split.BackgroundColor3 = C.silver
	split.Position = UDim2.new(0, splitX, MONEY_SPLIT_INSET, 0)
	split.Size = UDim2.new(0, 1, 1 - 2 * MONEY_SPLIT_INSET, 0)
	local eagles = moneyCell(money.root, "Eagles", "eagle", C.steel, splitX + math.round(MONEY_INSET * mk), mk, layout.text.money)

	-- The menu buttons ------------------------------------------------------------------
	local menu = layout.menu
	local menuK = menu.size / MENU_DESIGN
	local capRenders: { (Keys.Mode) -> () } = {}
	type MenuButton = { tab: string, cap: Frame, caps: Keys.Caps }
	local buttons: { MenuButton } = {}
	for i, id in menu.ids do
		local tab = MENU_TABS[id]
		assert(tab, `HudLayout: no hub tab for the menu button '{id}'`)
		local plate = Core.plate(moneyGroup, id, {
			radius = math.round(MENU_RADIUS * menuK),
			edge = math.max(2, math.round(MENU_EDGE * menuK)),
			button = true,
			z = 2,
		})
		local root = plate.root :: TextButton
		Core.place(root, menu.x + (i - 1) * menu.step, menu.y, menu.size, menu.size)
		local icon = Core.icon(root, id, layout.text.menuIcon, C.silverHi, 3)
		Core.pressable(root, 1.06, 0.96, function(over: boolean)
			plate.setLook(if over then "hover" else "idle")
			icon.ImageColor3 = if over then C.gold else C.silverHi
		end)
		root.Activated:Connect(function()
			actions.openTab(tab)
		end)
		local cap = Core.frame(root, "Cap", 4)
		cap.AnchorPoint = Vector2.new(0.5, 1)
		cap.Position = UDim2.new(0.5, 0, 1, MENU_CAP_DROP * menuK)
		table.insert(buttons, { tab = tab, cap = cap, caps = { keyboard = nil, gamepad = nil } })
	end
	local function renderCaps(m: Keys.Mode)
		local textSize = layout.text.menuKey
		for _, b in buttons do
			b.cap:ClearAllChildren()
			local text = Keys.pick(b.caps, m)
			b.cap.Visible = text ~= nil
			if text then
				local badge = Core.keyBadge(b.cap, text, math.round(textSize * MENU_CAP_PER_TEXT), textSize, 4)
				b.cap.Size = badge.Size
			end
		end
	end
	table.insert(capRenders, renderCaps)

	-- The quest card ------------------------------------------------------------------
	local questGroup = HudLayout.group(gui, layout.anchors.quest, layout)
	questGroup.Name = "Quest"
	local q = layout.quest
	local qk = layout.text.quest / QUEST_DESIGN_TEXT
	local function px(n: number): number
		return math.round(n * qk)
	end
	local card = Core.plate(questGroup, "TrackedQuest", {
		radius = px(QUEST_RADIUS),
		edge = math.max(2, px(QUEST_EDGE)),
		button = true,
		z = 2,
	})
	local cardRoot = card.root :: TextButton
	-- Pinned by its top right, so a shorter card (fewer rows) keeps its corner.
	cardRoot.AnchorPoint = Vector2.new(1, 0)
	cardRoot.Position = UDim2.fromOffset(q.x + q.w, q.y)
	cardRoot.Visible = false
	Core.pressable(cardRoot, 1.02, 0.98, function(over: boolean)
		card.setLook(if over then "hover" else "idle")
	end)
	cardRoot.Activated:Connect(function()
		actions.openTab("Quests")
	end)
	local inset = px(QUEST_INSET)
	local iconSize = px(QUEST_ICON)
	local headIcon = Core.icon(cardRoot, "quests", iconSize, C.gold, 3)
	headIcon.Position = UDim2.fromOffset(inset + iconSize / 2, px(QUEST_HEAD_Y) + iconSize / 2)
	local title = Core.text(cardRoot, "Title", {
		font = F.display,
		size = layout.text.questTitle,
		colour = C.silverHi,
		tracking = QUEST_TRACKING,
		alignX = Enum.TextXAlignment.Left,
		z = 3,
	})
	local titleX = inset + iconSize + px(QUEST_ICON_GAP)
	title.label.Position = UDim2.fromOffset(titleX, px(QUEST_HEAD_Y))
	title.label.Size = UDim2.fromOffset(q.w - titleX - inset - px(DISTANCE_ROOM), iconSize)
	title.label.TextTruncate = Enum.TextTruncate.AtEnd
	local distanceSize = math.round(layout.text.quest * QUEST_DISTANCE_TEXT)
	local distance = Core.text(cardRoot, "Distance", {
		font = F.semibold,
		size = distanceSize,
		colour = C.toneLight,
		alignX = Enum.TextXAlignment.Right,
		z = 3,
	})
	distance.label.AnchorPoint = Vector2.new(1, 0)
	distance.label.Position = UDim2.new(1, -inset, 0, px(QUEST_DISTANCE_Y))
	distance.label.AutomaticSize = Enum.AutomaticSize.X
	distance.label.Size = UDim2.fromOffset(0, distanceSize)
	local rule = Core.rule(cardRoot, "Rule", 1.5, px(QUEST_RULE_STAR), px(6), 3)
	rule.root.AnchorPoint = Vector2.new(0, 0.5)
	rule.root.Position = UDim2.fromOffset(inset, px(QUEST_RULE_Y))
	rule.layout(q.w - 2 * inset, QUEST_RULE_STAR_AT)

	-- The quest's line: a tick box, the words and the count.
	local rowSize = layout.text.quest
	local row = Core.frame(cardRoot, "Line", 3)
	row.Position = UDim2.fromOffset(inset, px(QUEST_ROW_Y))
	row.Size = UDim2.new(1, -2 * inset, 0, math.round(rowSize * 1.2))
	local boxSize = px(QUEST_BOX)
	local tickBox = Core.frame(row, "Box", 3)
	tickBox.AnchorPoint = Vector2.new(0, 0.5)
	tickBox.Position = UDim2.fromScale(0, 0.5)
	tickBox.Size = UDim2.fromOffset(boxSize, boxSize)
	Core.corner(tickBox, UDim.new(0, math.max(2, px(3))))
	local boxRim = Core.stroke(tickBox, C.silver, 1.5, 1 - QUEST_BOX_ALPHA)
	local tick = Core.icon(tickBox, "check", boxSize, C.gold, 4)
	tick.Position = UDim2.fromScale(0.5, 0.5)
	tick.Visible = false
	local count = Core.text(row, "Count", { font = F.bold, size = rowSize, colour = C.gold, alignX = Enum.TextXAlignment.Right, z = 3 })
	count.label.AnchorPoint = Vector2.new(1, 0)
	count.label.Position = UDim2.fromScale(1, 0)
	count.label.AutomaticSize = Enum.AutomaticSize.X
	count.label.Size = UDim2.fromScale(0, 1)
	local words = Core.text(row, "Words", { font = F.body, size = rowSize, colour = ROW_TEXT, alignX = Enum.TextXAlignment.Left, z = 3 })
	local wordsX = boxSize + px(QUEST_BOX_GAP)
	words.label.Position = UDim2.fromOffset(wordsX, 0)
	words.label.TextTruncate = Enum.TextTruncate.AtEnd

	-- One row drawn of the layout's questRows: the card is that much shorter.
	local cardH = q.h - (layout.questRows - 1) * px(QUEST_ROW_STEP)
	cardRoot.Size = UDim2.fromOffset(q.w, cardH)

	local shownDistance: string? = nil
	local function fitRow()
		words.label.Size = UDim2.new(1, -wordsX - (if count.label.Visible then px(COUNT_ROOM) else 0), 1, 0)
	end
	fitRow()

	return {
		setMoney = function(data: any?)
			local d = if type(data) == "table" then Kit.num(data.dollars) else nil
			local e = if type(data) == "table" then Kit.num(data.eagles) else nil
			money.root.Visible = d ~= nil or e ~= nil
			dollars.set(d)
			eagles.set(e)
			split.Visible = d ~= nil and e ~= nil
		end,
		setQuest = function(data: any?)
			local line = if type(data) == "table" and data.line ~= nil then tostring(data.line) else nil
			cardRoot.Visible = line ~= nil
			if line == nil or type(data) ~= "table" then
				return
			end
			title.set(if data.title ~= nil then tostring(data.title) else "Quest")
			local text, have, need = string.match(line, COUNT_PATTERN)
			local done = false
			if text and have and need then
				local got, wanted = tonumber(have) :: number, tonumber(need) :: number
				done = wanted > 0 and got >= wanted
				words.set(text)
				count.set(`{got}/{wanted}`)
				count.label.Visible = true
			else
				words.set(line)
				count.label.Visible = false
			end
			words.label.TextColor3 = if done then C.toneLight else ROW_TEXT
			count.label.TextColor3 = if done then C.toneLight else C.gold
			boxRim.Color = if done then C.goldRim else C.silver
			boxRim.Transparency = if done then 0 else 1 - QUEST_BOX_ALPHA
			tick.Visible = done
			fitRow()
		end,
		setDistance = function(text: string?)
			if text == shownDistance then
				return
			end
			shownDistance = text
			distance.label.Visible = text ~= nil
			distance.set(text or "")
		end,
		setKeys = function(keysFor: (tab: string?) -> (Enum.KeyCode?, Enum.KeyCode?))
			local hubKey, hubButton = keysFor(nil)
			for _, b in buttons do
				local key, button = keysFor(b.tab)
				if b.tab == "Inventory" then
					-- The hub opens on Inventory: no gamepad button of its own, so it shows the hub's (View).
					key, button = key or hubKey, button or hubButton
				end
				b.caps = {
					keyboard = if key then Keys.text(key) else nil,
					gamepad = if button then Keys.text(button) else nil,
				}
			end
			renderCaps(mode)
		end,
		setMode = function(m: Keys.Mode)
			mode = m
			for _, render in capRenders do
				render(m)
			end
		end,
	}
end

return Corner
