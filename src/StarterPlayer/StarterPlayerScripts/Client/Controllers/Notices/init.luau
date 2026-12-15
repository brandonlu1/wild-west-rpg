--!strict
--[[
	Notices (client): the popups over the HUD, built from the menu shell's
	parts as on the "Popups, restyled from the shell" canvas.

	  Feed     what you picked up, a row each, the same thing adding up
	  Gains    "+380 XP" by the XP line; money under the money plate where
	           the layout has room (none since PC's plate went), else in the
	           pick-ups
	  Toasts   short notes, two at a time, repeats counting up
	  Moments  level up, a skill up, a quest done, a place found, a new find
	           (one glass line instead in a fight or with the HUD quiet)
	  Cards    invites that wait (tucking into the Inventory button, or on PC
	           a bag of their own, when left alone) and world events
	  Window   the sell confirm, the one popup that stops play

	When each shows is Shared/Notices/Queue; what they say, Shared/Notices/
	Words. Everything is drawn from the queue every frame while something
	moves, and nothing runs while nothing does.

	Fed through ScreenController: the server's UiPush "toast", "moment",
	"pickup", "event" and "gain" (Server/Services/Core/UiBridge), the
	invite popups (Words.ASKS) and SellConfirm (claimPopup), the hud bit
	StarChart (a Star Chart pass ping: the world-event card, STAR CHART its
	kicker, once per ping) and ScreenController.toast for client notes.

	Keys: Y and N answer the invite showing, or the sell window (the
	gamepad's A and B too while it's open); M marks a world event on the map
	instead of opening the Map; Tab, B, the View button, the Inventory
	button or the bag give tucked invites back instead of opening the hub.
	TODO: gamepad answers for invites (A is Jump and B closes the menu, so
	they only answer the window that stops play), and key caps that follow
	the gamepad (the PC layout always shows Y and N).

	For other controllers:
	  Notices.setHudLevel(level)   "full" | "quiet" | "off" (the Settings page, later)
	  Notices.windowOpen() -> boolean
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Queue = require(ReplicatedStorage.Shared.Notices.Queue)
local Words = require(ReplicatedStorage.Shared.Notices.Words)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Keys = require(script:FindFirstAncestor("Client").Ui.Keys)
local Cards = require(script.Cards)
local Feed = require(script.Feed)
local Gains = require(script.Gains)
local Moments = require(script.Moments)
local Toasts = require(script.Toasts)
local View = require(script.View)
local Window = require(script.Window)

local Notices = {}

local HudLayout = Ui.HudLayout

local DISPLAY_ORDER = 15 -- over the menu shell (11), screens and popups (12 to 14)
local PRIORITY_ABOVE_MENU = 1001 -- the menu shell's keys sit at Movement's priority + 1000
local SELL_POPUP = "SellConfirm"
local SELL_YES = "SellConfirm.Yes"
local SELL_NO = "SellConfirm.No"
local MAP_WAYPOINT = "Map.Waypoint"
local TONE_ICONS: { [Queue.Tone]: string } = { plain = "", good = "check", gift = "gift", bad = "warn" }
local GAIN_WORDS: { [Queue.GainKind]: string? } = { dollars = Words.DOLLARS, eagles = Words.EAGLES }
local HUD_LEVELS: { Queue.HudLevel } = { "full", "quiet", "off" }

export type Sample = { name: string, run: () -> () }

local controllers: any -- every other controller, by name (set in init)
local layout = HudLayout.current()
local gui: ScreenGui
local queue: Queue.Queue
local views: { View.View } = {}
local hudLevel: Queue.HudLevel = "full"
local menuOpen = false
local devFight = false -- the dev list's fight, to see moments go compact without a boss
local stepping: RBXScriptConnection? = nil
local answerKeys: InputContext
local windowKeys: InputContext

local function now(): number
	return os.clock()
end

local function screens(): any
	return controllers.ScreenController
end

-- Drawing ----------------------------------------------------------------------

local function inFight(): boolean
	return devFight or Ui.Glass.bossBarShowing()
end

local function askAnswerable(at: number): boolean
	local card = queue:visibleCard(at, "ask")
	return card ~= nil and card.closedAt == nil and card.tuckAt == nil
end

local function step()
	local at = now()
	queue:setFight(at, inFight())
	queue:settle(at, hudLevel)
	local state: View.Now = { now = at, queue = queue, level = hudLevel, hudShown = not menuOpen }
	for _, view in views do
		view.draw(state)
	end
	local windowUp = queue:windowOpen()
	answerKeys.Enabled = windowUp or askAnswerable(at)
	windowKeys.Enabled = windowUp
	if not queue:busy(at) and stepping then
		stepping:Disconnect()
		stepping = nil
	end
end

-- Something changed: draw every frame until nothing moves.
local function wake()
	if stepping == nil then
		stepping = RunService.RenderStepped:Connect(step)
	end
end

-- Adding -----------------------------------------------------------------------

local function toast(text: string, tone: string?, icon: string?)
	local t: Queue.Tone = "plain"
	if Queue.isTone(tone) then
		t = tone :: Queue.Tone
	elseif tone ~= nil then
		warn(`[Notices] no toast tone '{tone}' ("plain", "good", "gift", "bad" or nil); shown plain`)
	end
	queue:toast(now(), text, t, icon or TONE_ICONS[t])
	wake()
end

local function moment(data: any)
	local ok, why = Words.check(data)
	if not ok then
		warn(`[Notices] a moment that can't be drawn ({why}); dropped`)
		return
	end
	queue:moment(now(), data)
	wake()
end

-- `count` came into the bag; `overflowed` of them (none if nil) wait for room, the bag being full.
local function pickup(item: string, count: number, overflowed: number?)
	local def = Items[item]
	if def == nil then
		warn(`[Notices] no item '{item}' in Tables/Items to show as picked up`)
		return
	end
	if count <= 0 then
		return
	end
	local waiting = math.clamp(overflowed or 0, 0, count)
	if waiting < count then
		queue:pickup(now(), { key = item, kind = "item", name = def.name, item = item, n = count - waiting }, hudLevel)
	end
	if waiting > 0 then
		queue:pickup(now(), { key = `full {item}`, kind = "full", name = def.name, item = item, n = waiting }, hudLevel)
	end
	wake()
end

local function event(data: any)
	local ok, why = Words.checkEvent(data)
	if not ok then
		warn(`[Notices] a world event that can't be drawn ({why}); dropped`)
		return
	end
	local shown = data
	if data.item ~= nil and Items[data.item] == nil then
		warn(`[Notices] world event item '{tostring(data.item)}' is not in Tables/Items; shown without it`)
		shown = table.clone(data)
		shown.item = nil
	end
	queue:event(now(), shown)
	wake()
end

local function gain(kind: string, amount: number)
	if not Queue.isGainKind(kind) then
		warn(`[Notices] no gain kind '{kind}' ("xp", "dollars" or "eagles")`)
		return
	end
	if amount <= 0 then
		return
	end
	local k = kind :: Queue.GainKind
	queue:gain(now(), k, amount, hudLevel, GAIN_WORDS[k])
	wake()
end

-- Answers ----------------------------------------------------------------------

local function answerAsk(yes: boolean)
	local at = now()
	queue:settle(at, hudLevel)
	local card = queue:answer(at, yes)
	if card == nil then
		return
	end
	wake()
	local data = card.data
	local ask = Words.ASKS[data.popup]
	local done = function()
		if yes then
			toast(Words.fill(ask.yes, data.from), "good", "check")
		end
	end
	if data.isSample then
		done()
		return
	end
	local intent = `{data.popup}.{if yes then "Accept" else "Decline"}`
	screens().request(intent, { token = data.token }, function(ok: boolean, err: string?)
		if ok then
			done()
		else
			toast(screens().describe(intent, err), "bad")
		end
	end)
end

local function answerWindow(yes: boolean)
	local w = queue:closeWindow(now(), if yes then "yes" else "no")
	if w == nil then
		return
	end
	wake()
	local data = w.data
	if data.isSample then
		return
	end
	local intent = if yes then SELL_YES else SELL_NO
	screens().request(intent, { token = data.token }, function(ok: boolean, err: string?)
		if not ok and yes then
			toast(screens().describe(intent, err), "bad")
		end
	end)
end

local function answer(yes: boolean)
	if UserInputService:GetFocusedTextBox() then
		return -- typing in chat
	end
	if queue:windowOpen() then
		answerWindow(yes)
	else
		answerAsk(yes)
	end
end

-- The world event showing goes on the map. Returns whether one did.
local function markEvent(): boolean
	local at = now()
	queue:settle(at, hudLevel)
	local card = queue:markEvent(at)
	if card == nil then
		return false
	end
	wake()
	local data = card.data
	if type(data.mapped) == "string" then
		toast(data.mapped, "plain", "pin")
	end
	if type(data.place) == "string" then
		screens().request(MAP_WAYPOINT, { place = data.place })
	end
	return true
end

-- Gives the tucked invites back; false when none wait.
local function reopenTucked(): boolean
	local at = now()
	queue:settle(at, hudLevel)
	if queue:reopen(at) > 0 then
		wake()
		return true
	end
	return false
end

-- ScreenController asks before the hub opens (Tab, B, View, the Inventory button) or the Map does (M).
local function intercept(tab: string): boolean
	if tab == "Map" then
		return markEvent()
	elseif tab == "Inventory" then
		return reopenTucked()
	end
	return false
end

-- The bag's cap: B, or on a gamepad the View button (both reach intercept above).
local function bagCaps(): Keys.Caps
	local inventoryKey = screens().keysFor("Inventory")
	local _, hubButton = screens().keysFor(nil)
	return Keys.caps(inventoryKey, hubButton)
end

-- The invite popups and the sell confirm --------------------------------------------

local function askView(id: string, ask: Words.Ask): any
	return {
		show = function(data: any, isSample: boolean)
			if type(data) ~= "table" or type(data.from) ~= "string" or type(data.what) ~= "string" then
				warn(`[Notices] {id} needs from, what and token; not shown`)
				return
			end
			queue:ask(now(), {
				popup = id,
				from = data.from,
				-- A sample shows your own headshot, as a real invite shows the asker's.
				userId = if isSample then Players.LocalPlayer.UserId else data.userId,
				token = data.token,
				label = ask.label,
				icon = ask.icon,
				what = Words.askWhat(data.what),
				isSample = isSample,
			})
			wake()
		end,
		-- The server took it back (it lapsed, or the asker left).
		hide = function()
			queue:withdraw(now(), function(card: Queue.Card): boolean
				return card.kind == "ask" and card.data.popup == id
			end)
			wake()
		end,
	}
end

local sellView = {
	show = function(data: any, isSample: boolean)
		if type(data) ~= "table" or type(data.key) ~= "string" or type(data.price) ~= "number" or data.price < 0 then
			warn("[Notices] SellConfirm needs { key (Tables/Items), price (dollars), token }; not shown")
			return
		end
		local sale: Window.Sale = { key = data.key, price = data.price, token = data.token, isSample = isSample }
		queue:openWindow(now(), sale)
		wake()
	end,
	hide = function()
		queue:closeWindow(now(), "gone")
		wake()
	end,
}

-- A Star Chart pass ping (hud bit "StarChart": { ping, sub?, where?, place? }) as a world-event card.
local STAR_CHART_KICKER = "Star Chart"
local STAR_CHART_ITEM = "StarsteelShard"
local STAR_CHART_ICON = "shard"
local lastPing: string? = nil

local function starChart(data: any?)
	if type(data) ~= "table" or data.ping == nil then
		lastPing = nil
		return
	end
	local where = if data.where ~= nil then tostring(data.where) else nil
	local ping = tostring(data.ping)
	local key = `{ping}\0{where or ""}`
	if key == lastPing then
		return
	end
	lastPing = key
	event({
		kicker = STAR_CHART_KICKER,
		title = ping,
		sub = if data.sub ~= nil then tostring(data.sub) else where,
		item = STAR_CHART_ITEM,
		icon = STAR_CHART_ICON,
		mapped = if where then `{where} marked on your map` else nil,
		place = if type(data.place) == "string" then data.place else nil,
	})
end

-- The dev list's samples (F6) -----------------------------------------------------

local EVENT_SAMPLE = {
	kicker = "World event",
	title = "Star-fall at Copper Creek",
	sub = "Starsteel lies where it lands, for 5 minutes",
	item = "StarsteelShard",
	icon = "shard",
	mapped = "Copper Creek marked on your map",
}

local samples: { Sample } = {
	{
		name = "Pick-ups",
		run = function()
			pickup("CopperOre", 2)
			pickup("WolfPelt", 1)
			pickup("StarsteelShard", 1)
		end,
	},
	{
		name = "Bag full",
		run = function()
			pickup("CopperOre", 2, 2)
		end,
	},
	{
		name = "XP and money",
		run = function()
			gain("xp", 380)
			gain("dollars", 120)
			gain("eagles", 20)
		end,
	},
	{
		name = "Toasts",
		run = function()
			toast("Bounty paid", "good")
			toast("Eli sent you 2 Field Tonic", "gift")
			toast("You need a Pick", "bad")
		end,
	},
	{
		name = "World event",
		run = function()
			event(table.clone(EVENT_SAMPLE))
		end,
	},
	{
		name = "Burst (everything at once)",
		run = function()
			gain("xp", 120)
			gain("dollars", 40)
			pickup("CoyoteHide", 1)
			moment(Words.levelUp(13, { points = 1, health = 2, eagles = 20 }))
			toast("Eli sent you 2 Field Tonic", "gift")
			toast("You need a Pick", "bad")
			screens().open("TradeRequest")
			event(table.clone(EVENT_SAMPLE))
		end,
	},
	{
		name = "Fight on/off (moments go compact)",
		run = function()
			devFight = not devFight
			wake()
		end,
	},
	{
		name = "HUD level (full, quiet, off)",
		run = function()
			local at = table.find(HUD_LEVELS, hudLevel) or 1
			Notices.setHudLevel(HUD_LEVELS[at % #HUD_LEVELS + 1])
			print(`[Notices] HUD level {hudLevel}`)
		end,
	},
}

-- Keys ---------------------------------------------------------------------------

local function keys(name: string, priority: number, actions: { { any } }): InputContext
	local context = Instance.new("InputContext")
	context.Name = name
	context.Priority = priority
	context.Sink = true
	context.Enabled = false
	for _, spec in actions do
		local action = Instance.new("InputAction")
		action.Name = spec[1]
		action.Type = Enum.InputActionType.Bool
		for i, key in spec[2] do
			local binding = Instance.new("InputBinding")
			binding.Name = `{spec[1]}{i}`
			binding.KeyCode = key
			binding.Parent = action
		end
		action.Pressed:Connect(spec[3])
		action.Parent = context
	end
	return context
end

-- Public -------------------------------------------------------------------------

function Notices.setHudLevel(level: Queue.HudLevel)
	assert(table.find(HUD_LEVELS, level), `Notices: no HUD level '{level}'`)
	hudLevel = level
	wake()
end

function Notices.windowOpen(): boolean
	return queue:windowOpen()
end

-- Lifecycle ----------------------------------------------------------------------

Notices.Needs = { "ScreenController" }

function Notices.init(registry)
	controllers = registry
	gui = HudLayout.screen("Notices", DISPLAY_ORDER)
	queue = Queue.new({
		device = if layout.name == "phone" then "phone" else "pc",
		moneyInFeed = layout.notices.purse == nil, -- no room under a money plate for its chips
		feedRows = layout.notices.feed.most,
		toastsShown = layout.notices.toasts.most,
	})
	views = {
		Feed.new(gui, layout),
		Gains.new(gui, layout),
		Toasts.new(gui, layout),
		Moments.new(gui, layout),
		Cards.new(gui, layout, function(kind: Queue.CardKind, yes: boolean)
			if kind == "event" then
				markEvent()
			else
				answerAsk(yes)
			end
		end, {
			reopen = function()
				reopenTucked()
			end,
			caps = bagCaps(),
		}),
		Window.new(gui, layout, answerWindow),
	}

	local priority = Movement.Config.Input.priority + PRIORITY_ABOVE_MENU
	answerKeys = keys("NoticeAnswers", priority, {
		{ "Yes", { Enum.KeyCode.Y }, function()
			answer(true)
		end },
		{ "No", { Enum.KeyCode.N }, function()
			answer(false)
		end },
	})
	windowKeys = keys("NoticeWindow", priority, {
		{ "WindowYes", { Enum.KeyCode.ButtonA }, function()
			answerWindow(true)
		end },
		{ "WindowNo", { Enum.KeyCode.ButtonB }, function()
			answerWindow(false)
		end },
	})

	local screenController = screens()
	screenController.claimNotices({
		toast = toast,
		moment = moment,
		pickup = pickup,
		event = event,
		gain = gain,
		intercept = intercept,
		samples = samples,
	})
	for id, ask in Words.ASKS do
		screenController.claimPopup(id, askView(id, ask))
	end
	screenController.claimPopup(SELL_POPUP, sellView)
	screenController.onMenu(function(open: boolean)
		menuOpen = open
		wake()
	end)
end

function Notices.start()
	screens().claimHud("StarChart", starChart)
	local player = Players.LocalPlayer
	answerKeys.Parent = player
	windowKeys.Parent = player
	gui.Parent = player:WaitForChild("PlayerGui")
end

return Notices
