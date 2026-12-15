--!strict
--[[
	DialogueController: talking with the townsfolk (the approved talk screen,
	docs/dialogue.md). E on a townsperson with a talk asks the server
	(Npc/Dialogue), which opens the Dialogue screen; this walks the talk's
	lines (Tables.Dialogues) on the device and asks the server only for the
	quest actions.

	  open: the camera swings in (Shot), the bubble rises, then node by node:
	    line     types in; NEXT goes on (GOODBYE on the last)
	    choice   types in, then 2 to 4 answers
	    offer    types in, then the quest card: ACCEPT (the server takes it,
	             ACCEPTED lands, the banner shows) or REJECT
	    turnIn   handed in as it shows; the `full` line if the reward won't fit
	  leave: GOODBYE, the X, gamepad B or Roblox's menu (the server is told),
	  or the server (out of reach, a hit, a new character). The screen fades
	  and the camera swings back.
	While a talk is up: the world's prompts and the HUD step away, the talk's
	keys sink the game's (Input), the touch controls hide, and once the camera
	is halfway in, every player's character hides (PlayerHiding).
	TalkMarks (hud bit): the ! and ? markers over the townsfolk (Prompt).

	A shop counter is a talk too (the Shop screen, opened by its keeper's
	Shop prompt through the server's Vendors): the same camera, bubble and
	name plate, with the counter's list, picked item and button (Counter) in
	place of the lines. The arrows move down the list, 1, 2 and 3 pick BUY,
	SELL or MAKE, the advance key presses the button once the keeper's line is out.
	A station's ticket window is one more counter (the Train screen, opened by
	its clerk's Tickets prompt through the server's Railway): its departures
	list, route and RIDE / SKIP TRIP (Tickets). Once a ticket is bought the
	talk ends and the TrainRide controller takes over.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Railway = require(ReplicatedStorage.Shared.Railway)
local Rules = require(ReplicatedStorage.Shared.Dialogue)
local VendorTable = require(ReplicatedStorage.Shared.Tables.Vendors)
local Typing = require(ReplicatedStorage.Shared.Dialogue.Typing)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Keys = require(UiFolder.Keys)
local PromptGate = require(UiFolder.PromptGate)
local Answers = require(script.Answers)
local Bubble = require(script.Bubble)
local Card = require(script.Card)
local Counter = require(script.Counter)
local Input = require(script.Input)
local Layout = require(script.Layout)
local PlayerHiding = require(script.PlayerHiding)
local Prompt = require(script.Prompt)
local Screen = require(script.Screen)
local Shot = require(script.Shot)
local Tickets = require(script.Tickets)

local SCREEN = "Dialogue"
local SHOP = "Shop" -- a counter, talked to (Counter)
local TRAIN = "Train" -- a station's ticket window, talked to (Tickets)
local MARKS = "TalkMarks"
local HOLDER = "Talk" -- PromptGate's owner and Hud.hide's reason
local TIMES = Layout.TIMES
-- Players hide once the camera is this far through its swing in, and show again as it passes
-- back: mid-move, the change reads as part of the move.
local HIDE_PLAYERS_FROM = 0.5
-- The talk screen's fonts (Core.F); Builder Sans SemiBold and Libre Baskerville download on first use.
local FONTS = { "body", "semibold", "bold", "heading" }

type Phase = "enter" | "talk" | "leaving"

type Session = {
	serial: any,
	screen: string, -- SCREEN, or a counter's screen (SHOP, TRAIN)
	data: any,
	talk: Rules.Talk?, -- nil at a counter
	sample: boolean,
	phase: Phase,
	openedAt: number,
	inputOn: boolean,
	shot: Shot.Shot?,
	node: Rules.Node?,
	line: Typing.Schedule?, -- the line typing in
	typedAt: number,
	typed: boolean,
	busy: boolean, -- the server is answering a quest action
	pickAt: number, -- answers and the card take picks from then (no stray double press)
	focus: number?,
	card: Card.Card?,
	accepted: boolean,
	leftAt: number?,
	render: RBXScriptConnection?,
	touchControls: boolean,
	cleaned: boolean,
}

local DialogueController = {}
DialogueController.Needs = { "ScreenController", "Hud", "InventoryController" }

local controllers: any
local layout = Layout.current()
local screen: Screen.Screen
local bubble: Bubble.Bubble
local answers: Answers.Answers
local banner: Card.Banner
local prompt: Prompt.Prompt
local input: Input.Input
local counter: Counter.Counter
local tickets: Counter.Counter
local current: Session? = nil

-- A counter screen's keeper (from its data) and the field that says which counter it is.
type CounterKind = { field: string, keeper: (data: any) -> { speaker: string, role: string }? }
local COUNTER_KINDS: { [string]: CounterKind } = {
	[SHOP] = {
		field = "shop",
		keeper = function(data)
			local vendor = if type(data.shop) == "string" then VendorTable[data.shop] else nil
			return vendor and vendor.keeper
		end,
	},
	[TRAIN] = {
		field = "station",
		keeper = function(data)
			local station = if type(data.station) == "string" then Railway.station(data.station) else nil
			return station and station.clerk
		end,
	},
}

-- The counter a session's screen draws, or nil for a talk.
local function counterOf(s: Session): Counter.Counter?
	return if s.screen == SHOP then counter elseif s.screen == TRAIN then tickets else nil
end

local function live(s: Session): boolean
	return current == s and s.phase ~= "leaving"
end

local function cardFor(s: Session, quest: string): any
	if type(s.data.cards) == "table" then
		for _, card in s.data.cards do
			if type(card) == "table" and card.quest == quest then
				return card
			end
		end
	end
	return nil
end

local function toast(intent: string, err: string?)
	local screens = controllers.ScreenController
	screens.toast(screens.describe(intent, err), "bad")
end

-- Leaving ---------------------------------------------------------------------

local function cleanup(s: Session)
	if s.cleaned then
		return
	end
	s.cleaned = true
	if s.render then
		s.render:Disconnect()
		s.render = nil
	end
	if s.card then
		s.card.destroy()
		s.card = nil
	end
	if current ~= s then
		return -- a newer talk has the screen
	end
	current = nil
	input.setEnabled(false)
	local c = counterOf(s)
	if c then
		c.close()
		bubble.setSay(nil)
	end
	answers.clear()
	bubble.enter(nil)
	bubble.setNext("hidden", false)
	screen.setOpen(false)
	PromptGate.release(HOLDER)
	controllers.Hud.hide(HOLDER, false)
	prompt.setHidden(false)
	PlayerHiding.set(false)
	GuiService.TouchControlsEnabled = s.touchControls
end

-- The screen's hide: the UI fades while the camera swings back.
local function leave(s: Session)
	if s.phase == "leaving" then
		return
	end
	s.phase = "leaving"
	s.leftAt = os.clock()
	input.setEnabled(false)
	local shot = s.shot
	if shot then
		shot.leave(function()
			cleanup(s)
		end)
	else
		task.delay(TIMES.uiOut, cleanup, s)
	end
end

-- Gone at once (a new talk took over).
local function abort(s: Session)
	s.phase = "leaving"
	if s.shot then
		s.shot.stop()
	end
	cleanup(s)
end

-- The player's own leave: the screen closes (calling leave) and tells the server.
local function finish(s: Session)
	if not live(s) then
		return
	end
	controllers.ScreenController.dismiss(s.screen)
	if live(s) then
		leave(s) -- the screen wasn't on record as open: nothing to tell
	end
end

-- Nodes -----------------------------------------------------------------------

local goTo: (s: Session, id: string?) -> ()

local function setFocus(s: Session, index: number?)
	s.focus = index
	answers.setFocus(if answers.count() > 0 then index else nil)
	if s.card then
		s.card.setFocus(if s.accepted then nil else index)
	end
end

local function say(s: Session, node: Rules.Node)
	s.line = Typing.schedule(node.say)
	s.typedAt = os.clock()
	s.typed = false
	bubble.setLine(node.say)
	local onward = node.kind == "line" or node.kind == "turnIn"
	bubble.setNext(if onward then "wait" else "hidden", onward and node.go == nil)
end

local function accepted(s: Session, node: Rules.Node)
	s.accepted = true
	local now = os.clock()
	local card = s.card
	if card then
		card.setFocus(nil)
		card.stamp(now)
	end
	local info = cardFor(s, node.quest :: string)
	banner.show(if info then info.name else node.quest :: string, now)
	task.delay(TIMES.acceptHold, function()
		if live(s) and s.node == node then
			goTo(s, node.accept)
		end
	end)
end

local function pickCard(s: Session, index: number)
	local node = s.node
	if not live(s) or node == nil or node.kind ~= "offer" or s.card == nil then
		return
	end
	if s.accepted or s.busy or os.clock() < s.pickAt then
		return
	end
	local quest = node.quest :: string
	if index == 1 then
		if s.sample then
			accepted(s, node)
			return
		end
		s.busy = true
		controllers.ScreenController.request("Dialogue.Accept", { quest = quest }, function(ok: boolean, err: string?)
			s.busy = false
			if not live(s) or s.node ~= node then
				return
			end
			if ok then
				accepted(s, node)
			else
				toast("Dialogue.Accept", err)
			end
		end)
	elseif index == 2 then
		if not s.sample then
			controllers.ScreenController.request("Dialogue.Reject", { quest = quest })
		end
		goTo(s, node.reject)
	end
end

local function pickAnswer(s: Session, index: number)
	local node = s.node
	if not live(s) or node == nil or node.kind ~= "choice" or os.clock() < s.pickAt then
		return
	end
	local answer = (node.answers :: { Rules.Answer })[index]
	if answer then
		goTo(s, answer.go)
	end
end

-- The line is all out: what comes after it shows.
local function typedOut(s: Session)
	s.typed = true
	if s.line then
		bubble.setShown(#s.line)
	end
	if counterOf(s) then
		return -- the counter's button is up all along
	end
	local node = s.node :: Rules.Node
	local now = os.clock()
	local gamepad = Keys.mode() == "gamepad"
	if node.kind == "line" or node.kind == "turnIn" then
		bubble.setNext("ready", node.go == nil)
	elseif node.kind == "choice" then
		local texts = {}
		for _, answer in node.answers :: { Rules.Answer } do
			table.insert(texts, answer.text)
		end
		answers.show(texts, now)
		s.pickAt = now + TIMES.pickLock
		setFocus(s, if gamepad then 1 else nil)
	elseif node.kind == "offer" then
		local info = cardFor(s, node.quest :: string)
		if info == nil then
			warn(`[DialogueController] no card for '{node.quest}' in the talk with '{s.data.npc}'`)
			finish(s)
			return
		end
		local card = Card.new(screen.groups.bottomRight, layout, info, function(index: number)
			pickCard(s, index)
		end)
		card.show(now)
		s.card = card
		s.pickAt = now + TIMES.pickLock
		setFocus(s, if gamepad then 1 else nil)
	end
end

local function handIn(s: Session, node: Rules.Node)
	if s.sample then
		say(s, node)
		return
	end
	s.busy = true
	s.line = nil
	bubble.setNext("wait", false)
	controllers.ScreenController.request("Dialogue.HandIn", { quest = node.quest }, function(ok: boolean, err: string?)
		s.busy = false
		if not live(s) or s.node ~= node then
			return
		end
		if ok then
			say(s, node)
		elseif err == Rules.NO_ROOM then
			goTo(s, node.full)
		else
			toast("Dialogue.HandIn", err)
			finish(s)
		end
	end)
end

goTo = function(s: Session, id: string?)
	local node = if id and s.talk then s.talk.nodes[id] else nil
	if node == nil then
		warn(`[DialogueController] the talk with '{s.data.npc}' has no node '{tostring(id)}'`)
		finish(s)
		return
	end
	answers.clear()
	if s.card then
		s.card.destroy()
		s.card = nil
	end
	s.node = node
	s.accepted = false
	s.focus = nil
	if node.kind == "turnIn" then
		handIn(s, node)
	else
		say(s, node)
	end
end

-- Going on: the talk's keys (advance) and a click or NEXT (tap). Only the keys
-- pick the highlighted answer or card button.
local function goOn(s: Session, byKey: boolean)
	local c = counterOf(s)
	if c then
		if not live(s) or s.phase ~= "talk" then
			return
		end
		if s.line and not s.typed then
			typedOut(s)
		elseif byKey then
			c.press()
		end
		return
	end
	if not live(s) or s.phase ~= "talk" or s.busy or s.node == nil then
		return
	end
	if not s.typed then
		if s.line then
			typedOut(s)
		end
		return
	end
	local node = s.node :: Rules.Node
	if node.kind == "choice" or node.kind == "offer" then
		if byKey and s.focus then
			if node.kind == "choice" then
				pickAnswer(s, s.focus)
			else
				pickCard(s, s.focus)
			end
		end
		return
	end
	if node.go then
		goTo(s, node.go)
	else
		finish(s)
	end
end

local function moveFocus(s: Session, step: number)
	local c = counterOf(s)
	if c then
		if live(s) and s.phase == "talk" then
			c.move(step)
		end
		return
	end
	if not live(s) or not s.typed then
		return
	end
	local count = if answers.count() > 0 then answers.count() elseif s.card and not s.accepted then 2 else 0
	if count == 0 then
		return
	end
	local at = if s.focus then (s.focus - 1 + step) % count + 1 elseif step > 0 then 1 else count
	setFocus(s, at)
end

-- Each frame of a talk.
local function step(s: Session, dt: number)
	local now = os.clock()
	local shot = s.shot
	local inNow = if shot then shot.progress() else 1
	-- a sample (the dev list) has no shot: nobody to keep in view
	PlayerHiding.set(shot ~= nil and inNow >= HIDE_PLAYERS_FROM)
	if s.phase == "enter" and inNow >= 1 then
		s.phase = "talk"
		bubble.enter(now)
		local c = counterOf(s)
		if c then
			c.open(s.data, now)
		else
			goTo(s, s.data.start)
		end
	end
	if not s.inputOn and s.phase ~= "leaving" and now - s.openedAt >= TIMES.openGuard then
		s.inputOn = true
		input.setEnabled(true)
	end
	if s.line and not s.typed and s.phase == "talk" then
		local shown = Typing.shown(s.line, now - s.typedAt)
		bubble.setShown(shown)
		if shown >= #s.line then
			typedOut(s)
		end
	end
	local alpha = if s.leftAt then 1 - math.clamp((now - s.leftAt) / TIMES.uiOut, 0, 1) else 1
	bubble.step(now, dt, alpha)
	answers.step(now, alpha)
	local card = s.card
	if card then
		card.step(now, alpha)
	end
	banner.step(now, alpha)
	local c = counterOf(s)
	if c then
		c.step(now, alpha)
	end
	screen.step(if shot then inNow else alpha, alpha)
end

-- Opening ---------------------------------------------------------------------

local function begin(data: any, isSample: boolean, screenId: string)
	local talk: Rules.Talk? = nil
	local speaker, role
	local kind = COUNTER_KINDS[screenId]
	if kind then
		local keeper = kind.keeper(data)
		if keeper == nil then
			warn(`[DialogueController] {screenId} counter '{tostring(data[kind.field])}' has no keeper`)
			task.defer(controllers.ScreenController.dismiss, screenId)
			return
		end
		speaker, role = keeper.speaker, keeper.role
	else
		talk = if type(data.npc) == "string" then Rules.get(data.npc) else nil
		if talk == nil then
			warn(`[DialogueController] no talk for '{tostring(data.npc)}'`)
			task.defer(controllers.ScreenController.dismiss, SCREEN)
			return
		end
		speaker, role = talk.speaker, talk.role
	end
	local s: Session = {
		serial = data.talk,
		screen = screenId,
		data = data,
		talk = talk,
		sample = isSample,
		phase = "enter",
		openedAt = os.clock(),
		inputOn = false,
		shot = nil,
		node = nil,
		line = nil,
		typedAt = 0,
		typed = false,
		busy = false,
		pickAt = 0,
		focus = nil,
		card = nil,
		accepted = false,
		leftAt = nil,
		render = nil,
		touchControls = GuiService.TouchControlsEnabled,
		cleaned = false,
	}
	current = s
	PromptGate.hold(HOLDER)
	controllers.Hud.hide(HOLDER, true)
	prompt.setHidden(true)
	GuiService.TouchControlsEnabled = false
	answers.clear()
	bubble.setSpeaker(speaker, role)
	bubble.setLine("")
	bubble.setNext("hidden", false)
	local opening = if screenId == SHOP then counter elseif screenId == TRAIN then tickets else nil
	bubble.setSay(if opening then opening.sayPlace else nil)
	bubble.enter(nil)
	-- A sample (the dev list) has no townsperson to look at: the camera stays.
	if not isSample and typeof(data.at) == "CFrame" then
		local model = if typeof(data.model) == "Instance" and data.model:IsA("Model") then data.model else nil
		s.shot = Shot.start(data.at, model)
	end
	screen.setOpen(true)
	s.render = RunService.RenderStepped:Connect(function(dt: number)
		step(s, dt)
	end)
end

local function show(screenId: string, data: any, isSample: boolean)
	if type(data) ~= "table" then
		return
	end
	local s = current
	if s and live(s) and s.screen == screenId and s.sample == isSample then
		local kind = COUNTER_KINDS[screenId]
		local c = counterOf(s)
		if kind and c and s.data[kind.field] == data[kind.field] then
			s.data = data -- fresh data after a trade
			if s.phase == "talk" then
				c.update(data)
			end
			return
		elseif screenId == SCREEN and s.serial == data.talk then
			s.data = data -- the same talk pushed again: keep its newest cards
			return
		end
	end
	if s then
		abort(s)
	end
	begin(data, isSample, screenId)
end

local function hide(screenId: string)
	local s = current
	if s and s.screen == screenId then
		leave(s)
	end
end

-- The counter's hooks into the talk and the rest of the game.
local function counterHooks(): Counter.Hooks
	local function say(line: string)
		local s = current
		if s and live(s) and counterOf(s) then
			s.line = Typing.schedule(line)
			s.typedAt = os.clock()
			s.typed = false
			bubble.setLine(line)
		end
	end
	return {
		say = say,
		request = function(intent, payload, done)
			local s = current
			if s and s.sample then
				done(true, nil) -- the dev list's sample trades with nobody
				return
			end
			controllers.ScreenController.request(intent, payload, done)
		end,
		equip = function(item, done)
			local inventory = controllers.InventoryController
			local snapshot = inventory.get()
			local serial = nil
			if snapshot then
				for _, id in snapshot.bag do
					local record = snapshot.items[id]
					if record and record.key == item then
						serial = id
					end
				end
			end
			if serial == nil then
				done(false, "not in bag")
				return
			end
			inventory.request("equip", { id = serial }, function(ok: boolean, err: string?)
				done(ok, if ok then nil else inventory.describe(err))
			end)
		end,
		bag = function(): (number?, number?)
			local snapshot = controllers.InventoryController.get()
			if snapshot == nil then
				return nil, nil
			end
			return #snapshot.bag, snapshot.capacity
		end,
	}
end

-- The ticket window's hooks: its clerk's line, the server, and the talk ending once a ticket is bought.
local function ticketHooks(): Tickets.Hooks
	local hooks = counterHooks()
	return {
		say = hooks.say,
		request = hooks.request,
		boarded = function()
			local s = current
			if s and s.screen == TRAIN then
				finish(s) -- the ride (TrainRide) takes the screen from here
			end
		end,
	}
end

local function marksOf(data: any): { [string]: Rules.Mark }
	local marks: { [string]: Rules.Mark } = {}
	if type(data) == "table" and type(data.marks) == "table" then
		for _, entry in data.marks do
			if type(entry) == "table" and type(entry.npc) == "string" and (entry.mark == "offer" or entry.mark == "ready") then
				marks[entry.npc] = entry.mark
			end
		end
	end
	return marks
end

local function setKeys(mode: Keys.Mode)
	bubble.setKeys(mode)
	answers.setKeys(mode)
	screen.setKeys(mode)
	local s = current
	if s and s.card then
		s.card.setKeys(mode)
	end
	if s and live(s) and mode == "gamepad" and s.focus == nil and (answers.count() > 0 or (s.card and not s.accepted)) then
		setFocus(s, 1)
	end
end

function DialogueController.init(registry)
	controllers = registry
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local function withTalk(fn: (Session) -> ())
		return function()
			local s = current
			if s then
				fn(s)
			end
		end
	end
	screen = Screen.new(playerGui, layout, withTalk(function(s)
		goOn(s, false)
	end), withTalk(finish))
	bubble = Bubble.new(screen.groups.bottom, layout, withTalk(function(s)
		goOn(s, false)
	end))
	answers = Answers.new(screen.groups.bottomRight, layout, function(index: number)
		local s = current
		if s then
			pickAnswer(s, index)
		end
	end)
	banner = Card.banner(screen.groups.top, layout)
	counter = Counter.new(screen.groups, layout, counterHooks())
	tickets = Tickets.new(screen.groups, layout, ticketHooks())
	prompt = Prompt.new(playerGui)
	input = Input.new({
		advance = withTalk(function(s)
			goOn(s, true)
		end),
		leave = withTalk(function(s)
			local c = counterOf(s)
			if c and c.back() then
				return -- B closes the YOU BOUGHT card first
			end
			finish(s)
		end),
		pick = function(index: number)
			local s = current
			local c = if s then counterOf(s) else nil
			if s and c then
				if live(s) and s.phase == "talk" and index <= 3 then
					c.tab(index)
				end
				return
			end
			if s == nil or not s.typed then
				return
			end
			if answers.count() > 0 then
				pickAnswer(s, index)
			elseif s.card then
				pickCard(s, index)
			end
		end,
		focus = function(by: number)
			local s = current
			if s then
				moveFocus(s, by)
			end
		end,
	})
	setKeys(Keys.mode())

	for _, screenId in { SCREEN, SHOP, TRAIN } do
		registry.ScreenController.claimScreen(screenId, {
			show = function(data: any, isSample: boolean)
				show(screenId, data, isSample)
			end,
			hide = function()
				hide(screenId)
			end,
		})
	end
	registry.ScreenController.claimHud(MARKS, function(data: any)
		prompt.setMarks(marksOf(data))
	end)
end

-- Fetches the talk screen's fonts now, so the first talk doesn't show a stand-in while they load.
local function loadFonts()
	for _, name in FONTS do
		local params = Instance.new("GetTextBoundsParams")
		params.Text = "A"
		params.Font = Core.F[name]
		params.Size = 16
		local ok, err = pcall(TextService.GetTextBoundsAsync, TextService, params)
		if not ok then
			warn(`[DialogueController] font '{name}' did not load: {err}`)
		end
	end
end

function DialogueController.start()
	task.spawn(loadFonts)
	Keys.onMode(setKeys)
	controllers.InventoryController.onChanged(function()
		local s = current
		local c = if s then counterOf(s) else nil
		if c then
			c.refreshBag()
		end
	end)
	-- Roblox's menu (Escape) ends a talk, as it closes every world screen.
	GuiService.MenuOpened:Connect(function()
		local s = current
		if s then
			finish(s)
		end
	end)
end

return DialogueController
