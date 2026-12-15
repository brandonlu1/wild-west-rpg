--!strict
--[[
	Corner: the top right of the HUD, as on the HUD canvas.

	  money   dollars and Eagles on one plate; a gain pops the number
	  menu    glass buttons into the hub's tabs (Inventory and Settings on
	          phones), each with the key that opens it (Ui.Glass.MenuButton)
	  quest   the tracked quest: its title, the distance to the objective
	          (from the compass) and its line with a tick box and the
	          count ("Rattlesnake skins 3/5": the box ticks at 5/5); a tap
	          opens the Quests tab

	Each shows where the layout has it: PC has only the quest, under the
	minimap (its keys open the hub's tabs); phones have all three.

	Data, from the server's hud bits (ScreenController.claimHud):
	  "Money"         { dollars, eagles }
	  "TrackedQuest"  { title?, line }

	A private part of Hud.
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(UiFolder.Keys)
local MenuButton = require(UiFolder.Glass.MenuButton)
local Kit = require(script.Parent.Kit)

local Corner = {}

local C = Core.C
local F = Core.F
local T = Core.T

-- The hub tab each menu button opens, by its layout id (also its GlassArt icon).
local MENU_TABS: { [string]: string } = {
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
local QUEST_TRACKING = 0.06
local DISTANCE_ROOM = 64 -- kept right of the title for "1,240 m" (the title truncates)
local COUNT_PATTERN = "^(.-)%s*(%d+)%s*/%s*(%d+)%s*$" -- "Rattlesnake skins 3/5"

export type Corner = {
	setMoney: (data: any?) -> (),
	setQuest: (data: any?) -> (),
	setQuestHidden: (hidden: boolean) -> (), -- a run's objective takes the card's place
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

-- The money plate at `box`; returns what draws the server's Money bit on it.
local function moneyPlate(parent: Instance, layout: HudLayout.Layout, box: HudLayout.Box): (data: any?) -> ()
	local textSize = layout.text.money
	assert(textSize, `HudLayout: the {layout.name} layout has a money plate but no text.money`)
	local mk = textSize / MONEY_DESIGN_TEXT
	local money = Core.plate(parent, "Money", {
		radius = math.round(MONEY_RADIUS * mk),
		edge = math.max(2, math.round(MONEY_EDGE * mk)),
		z = 2,
	})
	Core.place(money.root, box.x, box.y, box.w, box.h)
	money.root.Visible = false
	local splitX = math.round(box.w * MONEY_SPLIT)
	local dollars = moneyCell(money.root, "Dollars", "coin", C.gold, math.round(MONEY_INSET * mk), mk, textSize)
	local split = Core.frame(money.root, "Split", 3)
	split.BackgroundTransparency = 1 - MONEY_SPLIT_ALPHA
	split.BackgroundColor3 = C.silver
	split.Position = UDim2.new(0, splitX, MONEY_SPLIT_INSET, 0)
	split.Size = UDim2.new(0, 1, 1 - 2 * MONEY_SPLIT_INSET, 0)
	local eagles = moneyCell(money.root, "Eagles", "eagle", C.steel, splitX + math.round(MONEY_INSET * mk), mk, textSize)
	return function(data: any?)
		local d = if type(data) == "table" then Kit.num(data.dollars) else nil
		local e = if type(data) == "table" then Kit.num(data.eagles) else nil
		money.root.Visible = d ~= nil or e ~= nil
		dollars.set(d)
		eagles.set(e)
		split.Visible = d ~= nil and e ~= nil
	end
end

function Corner.new(gui: Instance, layout: HudLayout.Layout, actions: { openTab: (tab: string) -> () }): Corner
	local moneyBox, menu = layout.money, layout.menu
	local moneyGroup: Frame? = nil
	if moneyBox or menu then
		local group = HudLayout.group(gui, layout.anchors.money, layout)
		group.Name = "Money"
		moneyGroup = group
	end

	-- Money ---------------------------------------------------------------------------
	local setMoney: (data: any?) -> () = function(_data: any?) end -- a layout with no plate shows none
	if moneyBox and moneyGroup then
		setMoney = moneyPlate(moneyGroup, layout, moneyBox)
	end

	-- The menu buttons ------------------------------------------------------------------
	type Entry = { tab: string, button: MenuButton.MenuButton }
	local buttons: { Entry } = {}
	if menu and moneyGroup then
		for i, id in menu.ids do
			local tab = MENU_TABS[id]
			assert(tab, `HudLayout: no hub tab for the menu button '{id}'`)
			local button = MenuButton.new(moneyGroup, {
				name = id,
				icon = id,
				size = menu.size,
				iconSize = layout.text.menuIcon,
				keySize = layout.text.menuKey,
			})
			Core.place(button.root, menu.x + (i - 1) * menu.step, menu.y, menu.size, menu.size)
			button.root.Activated:Connect(function()
				actions.openTab(tab)
			end)
			table.insert(buttons, { tab = tab, button = button })
		end
	end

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

	local row = Kit.tickRow(cardRoot, layout.text.quest, qk, 3)
	row.root.Position = UDim2.fromOffset(inset, px(QUEST_ROW_Y))
	row.root.Size = UDim2.new(1, -2 * inset, 0, row.root.Size.Y.Offset)

	-- One row drawn of the layout's questRows: the card is that much shorter.
	local cardH = q.h - (layout.questRows - 1) * px(QUEST_ROW_STEP)
	cardRoot.Size = UDim2.fromOffset(q.w, cardH)

	local shownDistance: string? = nil
	local hasLine, hidden = false, false

	return {
		setMoney = setMoney,
		setQuest = function(data: any?)
			local line = if type(data) == "table" and data.line ~= nil then tostring(data.line) else nil
			hasLine = line ~= nil
			cardRoot.Visible = hasLine and not hidden
			if line == nil or type(data) ~= "table" then
				return
			end
			title.set(if data.title ~= nil then tostring(data.title) else "Quest")
			local text, have, need = string.match(line, COUNT_PATTERN)
			if text and have and need then
				local got, wanted = tonumber(have) :: number, tonumber(need) :: number
				row.set(text, `{got}/{wanted}`, if wanted > 0 and got >= wanted then "done" else "now")
			else
				row.set(line, nil, "now")
			end
		end,
		setQuestHidden = function(on: boolean)
			hidden = on
			cardRoot.Visible = hasLine and not hidden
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
				b.button.setCaps(Keys.caps(key, button))
			end
		end,
		setMode = function(m: Keys.Mode)
			for _, b in buttons do
				b.button.setMode(m)
			end
		end,
	}
end

return Corner
