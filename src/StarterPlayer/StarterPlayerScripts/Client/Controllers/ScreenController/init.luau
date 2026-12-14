--!strict
--[[
	ScreenController (client)
	Plain placeholder screens for every UI surface in the design document
	(Shared/Screens), so the backends can be built before the real UI
	(user, 2026-12-03: "build a temporary style'd UI for all of the surfaces
	... dont try to make it look good ... add them so i can build the
	backends"). The look is a stand-in; the wiring is what stays.

	Architecture: HUD, menus and touch controls.
	Network: sends UiIntents, listens to UiPush (the server side is
	Services/Core/UiBridge).

	What it does:
	  - the Satchel hub (Tab, the gamepad's View button, the SATCHEL button on
	    phones; K Skills, J Journal, M Map): a tab bar over the working
	    inventory screen (InventoryController) and one placeholder per tab
	  - one screen at a time (p9): opening one closes the last; popups sit
	    above screens and close themselves when a button succeeds
	  - hud bits around the edges, each shown once the server sends its data
	  - toasts, two at a time (p9), and title cards one after another
	  - every button sends its intent with the declared arguments and shows
	    the server's answer under the buttons ("No backend yet for ...")
	  - labels over tagged parts (WorldLabels) and, in Studio or for the
	    owner, a list of every surface with its sample data (F6, DevList)

	For other controllers:
	  ScreenController.open(id, data?)   show a surface (data or its sample)
	  ScreenController.set(id, data)     new data; redraws it if it shows
	  ScreenController.close(id)
	  ScreenController.isOpen(id)
	  ScreenController.toast(text, tone?)  tone "good" | "bad" | nil
	  ScreenController.moment(text, sub?)
	  ScreenController.request(intent, payload?, done?(ok, error))
	  ScreenController.handle(intent, fn(payload) -> (ok?, error?))  for the
	      buttons Shared/Screens marks as handled on this device (Make.here)
	  ScreenController.describe(intent, error)   the error in plain words
	  ScreenController.claimHud(id, paint(data?, isSample))  a real HUD piece
	      (Hud) draws this hud bit instead of the placeholder box: paint gets
	      the server's data (in Studio the sample until data comes), nil to hide
	  ScreenController.claimScreen(id, view) -> ScreenGui  a real screen
	      controller draws this screen instead of the placeholder panel, into the
	      screen layer it gets back: view.show(data, isSample) on open and on new
	      data, view.hide() on close. Still one screen at a time, and closing
	      sends the closeIntent.
	  ScreenController.dismiss(id)  the player closed a claimed screen (its X,
	      Back): closes it and tells the server, as a panel's X does
	  ScreenController.toggleSatchel(tab?)  the Satchel button (Hud)

	Hud bits nobody claims stay hidden until data comes; F6 "All HUD samples"
	shows them in Studio.

	To build:
	  [ ] The real look (the polish board on the design canvas), per surface
	  [ ] Gamepad navigation (GuiService.SelectedObject) and B/Escape to close
	  [ ] Long lists draw only the rows that show (p9)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local Screens = require(ReplicatedStorage.Shared.Screens)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local DevList = require(script.DevList)
local Render = require(script.Render)
local WorldLabels = require(script.WorldLabels)

local ScreenController = {}

local Surfaces = Ui.Surfaces
local Tokens = Ui.Tokens
local C = Tokens.colour

local REQUEST_TIMEOUT = 30 -- a backend may wait on a DataStore or MarketplaceService
local MOMENTS_QUEUED = 6
local TOASTS_AT_ONCE = 2 -- p9: "Toasts, 2 at a time"
local TOAST_SECONDS = 3.5
local MOMENT_SECONDS = 2 -- p9: level up is two seconds and never blocks
local SIZES = {
	satchel = Vector2.new(680, 440),
	screen = Vector2.new(600, 420),
	popup = Vector2.new(440, 280),
}
local SHORTCUTS = {
	[Enum.KeyCode.K] = "Skills",
	[Enum.KeyCode.J] = "Journal",
	[Enum.KeyCode.M] = "Map",
}
-- where each hud place sits: position, anchor point, which way rows line up
local PLACES = {
	top = { UDim2.new(0.5, 0, 0, 70), Vector2.new(0.5, 0), Enum.HorizontalAlignment.Center },
	topLeft = { UDim2.new(0, 12, 0, 104), Vector2.new(0, 0), Enum.HorizontalAlignment.Left },
	topRight = { UDim2.new(1, -12, 0, 12), Vector2.new(1, 0), Enum.HorizontalAlignment.Right },
	left = { UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5), Enum.HorizontalAlignment.Left },
	-- right starts under the middle so the topRight column (money, zone, clock) has room above it
	right = { UDim2.new(1, -12, 0.55, 0), Vector2.new(1, 0), Enum.HorizontalAlignment.Right },
	bottomLeft = { UDim2.new(0, 34, 1, -74), Vector2.new(0, 1), Enum.HorizontalAlignment.Left },
	bottom = { UDim2.new(0.5, 0, 1, -112), Vector2.new(0.5, 1), Enum.HorizontalAlignment.Center },
	bottomRight = { UDim2.new(1, -12, 1, -112), Vector2.new(1, 1), Enum.HorizontalAlignment.Right },
}
local WORDS = {
	["timeout"] = "No answer from the server. Try again.",
	["unknown intent"] = "The server doesn't know that button.",
	["bad request"] = "The server refused that request.",
	["server error"] = "Something broke on the server.",
	["refused"] = "That didn't work.",
	["client error"] = "Something broke on this device.",
	["locked"] = "It's locked. Unlock it in your bag first.",
}

export type ScreenView = { show: (data: any, isSample: boolean) -> (), hide: () -> () }
-- root: the placeholder's frame or hud box; a claimed screen (view) has its own controller's
type Entry = { spec: any, root: GuiObject?, panel: any?, body: any?, view: ScreenView? }

local controllers: any -- every other controller, by name (set in init)
local localPlayer = Players.LocalPlayer
local isDev = RunService:IsStudio() or localPlayer.UserId == game.CreatorId
-- The placeholder hud boxes: off, as all 18 samples at once covered the
-- whole screen (user, 2026-12-03: "i cant see anything"). F6, All HUD
-- samples, still turns them on.
local SHOW_HUD_SAMPLES = false
-- The real HUD's pieces (claimHud) show only what a backend sends: their
-- samples together covered the screen once claimHud stopped overflowing
-- (user, 2026-12-04: "i cant' even see because of the overlay").
local CLAIMED_SAMPLES = false

local dataOf: { [string]: any } = {} -- what the server last sent, by surface
local shown: { [string]: Entry } = {} -- everything on screen, by surface
local claimed: { [string]: (any, boolean) -> () } = {} -- hud bits a real HUD piece draws (claimHud)
local claimShowing: { [string]: boolean } = {} -- which of those it last drew with data
local screenViews: { [string]: ScreenView } = {} -- screens a real controller draws (claimScreen)
local clientHandlers: { [string]: (any) -> (boolean?, string?) } = {}
local waiting: { [number]: ((boolean, string?) -> ()) | false } = {}
local nextRequest = 0
local hubOpen = false
local hubTab = "Inventory"
local orderOf: { [string]: number } = {}

local hudGui: ScreenGui
local screenGui: ScreenGui
local popupGui: ScreenGui
local confirmGui: ScreenGui
local noticeGui: ScreenGui
local anchors: { [string]: Frame } = {}
local tabBar: Frame
local toastList: Frame
local toastQueue: { { text: string, tone: string? } } = {}
local toastsShowing = 0
local toastCount = 0
local momentQueue: { { text: string, sub: string? } } = {}
local momentPlaying = false

-- Helpers -----------------------------------------------------------------

local function makeGui(name: string, order: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = order
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	return gui
end

-- Shrinks a fixed-size panel to fit small screens (phones), never grows it.
local function fit(root: GuiObject, size: Vector2, room: number)
	local camera = Workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	local scale = root:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	scale.Scale = math.clamp(math.min((view.X - 24) / size.X, (view.Y - room) / size.Y), 0.4, 1)
	scale.Parent = root
end

local function current(spec: any): (any, boolean)
	local data = dataOf[spec.id]
	if data ~= nil then
		return data, false
	end
	return spec.sample, true
end

function ScreenController.describe(intent: string, err: string?): string
	if err == "no backend yet" then
		return `No backend yet for {intent}.`
	elseif err == "no client handler yet" then
		return `Nothing on this device handles {intent} yet.`
	end
	return (err and WORDS[err]) or err or "That didn't work."
end

function ScreenController.request(intent: string, payload: { [string]: any }?, done: ((boolean, string?) -> ())?)
	local info = Screens.intent(intent)
	if info and info.clientOnly then
		task.spawn(function()
			local handler = clientHandlers[intent]
			if handler == nil then
				if done then
					done(false, "no client handler yet")
				end
				return
			end
			local ran, ok, err = pcall(handler, payload or {})
			if not ran then
				warn(`[ScreenController] {intent} failed: {ok}`)
				if done then
					done(false, "client error")
				end
				return
			end
			local refused = ok == false or (ok == nil and err ~= nil)
			if done then
				done(not refused, if refused then (err or "refused") else nil)
			end
		end)
		return
	end
	nextRequest += 1
	local id = nextRequest
	waiting[id] = done or false
	Net.send("UiIntents", id, intent, payload or {})
	task.delay(REQUEST_TIMEOUT, function()
		local callback = waiting[id]
		if callback ~= nil then
			waiting[id] = nil
			if callback then
				callback(false, "timeout")
			end
		end
	end)
end

-- Toasts and moments ------------------------------------------------------

local function showNextToast()
	if toastsShowing >= TOASTS_AT_ONCE then
		return
	end
	local item = table.remove(toastQueue, 1)
	if item == nil then
		return
	end
	toastsShowing += 1
	toastCount += 1
	local l = Instance.new("TextLabel")
	l.Name = "Toast"
	l.BackgroundColor3 = C.ink
	l.BackgroundTransparency = 0.1
	l.BorderSizePixel = 0
	l.FontFace = Tokens.font.body
	l.TextSize = 16
	l.TextColor3 = if item.tone == "good" then C.heal elseif item.tone == "bad" then C.ember else C.textOnInk
	l.AutomaticSize = Enum.AutomaticSize.XY
	l.Size = UDim2.new()
	l.LayoutOrder = toastCount
	l.Text = item.text
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = l
	l.Parent = toastList
	task.delay(TOAST_SECONDS, function()
		l:Destroy()
		toastsShowing -= 1
		showNextToast()
	end)
end

function ScreenController.toast(text: string, tone: string?)
	table.insert(toastQueue, { text = text, tone = tone })
	if #toastQueue > 8 then
		table.remove(toastQueue, 1)
	end
	showNextToast()
end

local function playNextMoment()
	if momentPlaying then
		return
	end
	local item = table.remove(momentQueue, 1)
	if item == nil then
		return
	end
	momentPlaying = true
	local card = Surfaces.titleCard(noticeGui, { text = item.text, sub = item.sub })
	card.play(MOMENT_SECONDS)
	task.delay(MOMENT_SECONDS + 0.1, function()
		card.root:Destroy()
		momentPlaying = false
		playNextMoment()
	end)
end

function ScreenController.moment(text: string, sub: string?)
	if #momentQueue >= MOMENTS_QUEUED then
		return -- title cards are for big moments; a flood of them is noise
	end
	table.insert(momentQueue, { text = text, sub = sub })
	playNextMoment()
end

-- Drawing -----------------------------------------------------------------

local closeSurface: (id: string, tell: boolean) -> ()
local openHub: (tab: string) -> ()
local closeHub: () -> ()

local confirming: GuiObject? = nil

-- One "Are you sure?" at a time: a second one replaces the first.
local function askConfirm(question: string, yes: () -> ())
	if confirming then
		confirming:Destroy()
	end
	local size = Vector2.new(420, 220)
	local panel = Surfaces.panel(confirmGui, { title = "Sure?", size = size })
	panel.close.Modal = true
	confirming = panel.root
	fit(panel.root, size, 40)
	local words = Instance.new("TextLabel")
	words.BackgroundTransparency = 1
	words.FontFace = Tokens.font.body
	words.TextSize = 16
	words.TextColor3 = C.ink
	words.TextWrapped = true
	words.Size = UDim2.new(1, 0, 1, -44)
	words.ZIndex = 3
	words.Text = question
	words.Parent = panel.content
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0, 1)
	row.Position = UDim2.fromScale(0, 1)
	row.Size = UDim2.new(1, 0, 0, 32)
	row.ZIndex = 3
	row.Parent = panel.content
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, 12)
	layout.Parent = row
	local function finish(go: boolean)
		if confirming == panel.root then
			confirming = nil
		end
		panel.root:Destroy()
		if go then
			yes()
		end
	end
	Render.smallButton(row, "Yes", "primary", 1, 110).button.Activated:Connect(function()
		finish(true)
	end)
	Render.smallButton(row, "No", "secondary", 2, 110).button.Activated:Connect(function()
		finish(false)
	end)
	panel.close.Activated:Connect(function()
		finish(false)
	end)
end

local draw: (entry: Entry) -> ()

local function press(entry: Entry, action: any, row: any)
	local body = entry.body
	if body == nil then
		return
	end
	local data = current(entry.spec)
	local payload, problem = Render.argsFor(action, row, data, body.inputs())
	if payload == nil then
		body.setMessage(problem or "Something is missing.", true)
		return
	end
	local function go()
		if shown[entry.spec.id] ~= entry then
			return -- the screen closed while "Are you sure?" was up
		end
		if entry.body then
			entry.body.setMessage(`{action.label}...`)
		end
		ScreenController.request(action.intent, payload, function(ok, err)
			local words = ScreenController.describe(action.intent, err)
			if shown[entry.spec.id] ~= entry or entry.body == nil then
				if not ok then
					ScreenController.toast(words, "bad")
				end
				return
			end
			if ok then
				entry.body.setMessage(`{action.label}: done.`)
				if entry.spec.group == "popup" then
					closeSurface(entry.spec.id, false)
				end
			else
				entry.body.setMessage(words, true)
				if entry.spec.group == "hud" then
					ScreenController.toast(words, "bad") -- hud bits have no message line
				end
			end
		end)
	end
	if action.confirm then
		askConfirm(action.confirm, go)
	else
		go()
	end
end

function draw(entry: Entry)
	if entry.view then
		entry.view.show(current(entry.spec))
		return
	end
	-- a push redraws the body: keep what was typed and where it was scrolled to
	local keep = if entry.body then entry.body.inputs() else nil
	local scroll = if entry.body then entry.body.scrollPosition() else nil
	if entry.body then
		entry.body.destroy()
	end
	local data, isSample = current(entry.spec)
	local panel = entry.panel
	local root = entry.root :: GuiObject
	local title = if panel then panel.title else root:FindFirstChild("Title")
	if title and title:IsA("TextLabel") then
		title.Text = string.upper(entry.spec.title .. (if isSample then " (sample)" else ""))
	end
	entry.body = Render.body(if panel then panel.content else root, entry.spec, data, {
		compact = panel == nil,
		keep = keep,
		scroll = scroll,
		devNote = if panel and isDev then `Opens: {entry.spec.opens}. Doc: {entry.spec.doc or "-"}` else nil,
		press = function(action, row)
			press(entry, action, row)
		end,
	})
end

local function openPanel(spec: any, gui: ScreenGui): Entry
	local size = spec.size or SIZES[spec.group] or SIZES.screen
	local panel = Surfaces.panel(gui, { title = spec.title, size = size })
	panel.root.Name = spec.id
	panel.close.Modal = true -- frees the mouse (aiming locks it to the centre)
	if spec.group == "satchel" then
		panel.root.Position = UDim2.new(0.5, 0, 0.5, 22) -- room for the tab bar
	end
	fit(panel.root, size, if spec.group == "satchel" then 120 else 60)
	local entry: Entry = { spec = spec, root = panel.root, panel = panel, body = nil }
	shown[spec.id] = entry
	panel.close.Activated:Connect(function()
		if spec.group == "satchel" then
			closeHub()
		else
			closeSurface(spec.id, true)
		end
	end)
	draw(entry)
	return entry
end

local function showHud(spec: any)
	local paint = claimed[spec.id]
	if paint then
		paint(current(spec))
		return
	end
	local entry = shown[spec.id]
	if entry then
		draw(entry)
		return
	end
	local box = Instance.new("Frame")
	box.Name = spec.id
	box.BackgroundColor3 = C.paper
	box.BackgroundTransparency = 0.1
	box.BorderSizePixel = 0
	box.AutomaticSize = Enum.AutomaticSize.Y
	box.Size = UDim2.fromOffset(210, 0)
	box.LayoutOrder = orderOf[spec.id] or 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.ink
	stroke.Thickness = 1
	stroke.Parent = box
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = box
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 2)
	layout.Parent = box
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.FontFace = Tokens.font.heading
	title.TextSize = 12
	title.TextColor3 = C.inkSoft
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Size = UDim2.new(1, 0, 0, 14)
	title.LayoutOrder = 0
	title.ZIndex = 3
	title.Name = "Title"
	title.Text = string.upper(spec.title)
	title.Parent = box
	box.Parent = anchors[spec.place] or anchors.left
	entry = { spec = spec, root = box, panel = nil, body = nil }
	shown[spec.id] = entry
	draw(entry)
end

function closeSurface(id: string, tell: boolean)
	local paint = claimed[id]
	if paint then
		paint(nil, false)
		return
	end
	local entry = shown[id]
	if entry == nil then
		return
	end
	shown[id] = nil
	if entry.view then
		entry.view.hide()
	else
		local root = entry.root :: GuiObject
		root:Destroy()
	end
	local closeIntent = entry.spec.closeIntent
	if tell and closeIntent then
		local info = Screens.intent(closeIntent)
		local payload = Render.argsFor({ args = info and info.args }, nil, (current(entry.spec)), {})
		ScreenController.request(closeIntent, payload or {})
	end
end

-- A screen that tells the server when it closes (a trade, a lobby) only
-- closes with its X, so a stray Tab or Satchel press can't cancel it.
local function busy(): boolean
	for _, entry in shown do
		if entry.spec.group == "screen" and entry.spec.closeIntent then
			return true
		end
	end
	return false
end

-- The Satchel hub ---------------------------------------------------------

local function tabIds(): { string }
	local out = { "Inventory" }
	for _, spec in Screens.list do
		if spec.group == "satchel" then
			table.insert(out, spec.id)
		end
	end
	return out
end

local function drawTabBar()
	for _, child in tabBar:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local ids = tabIds()
	for i, id in ids do
		local spec = Screens.get(id)
		local b = Render.smallButton(tabBar, if spec then spec.title else id, if id == hubTab then "primary" else "secondary", i, 92)
		b.button.Activated:Connect(function()
			openHub(id)
		end)
	end
	fit(tabBar, Vector2.new(#ids * 96, 40), 0)
end

function openHub(tab: string)
	-- one screen at a time (p9): screens and other tabs close
	for id, entry in shown do
		local group = entry.spec.group
		if group == "screen" or (group == "satchel" and id ~= tab) then
			closeSurface(id, group == "screen")
		end
	end
	hubOpen = true
	hubTab = tab
	tabBar.Visible = true
	drawTabBar()
	local inventory = controllers.InventoryController
	inventory.setSatchelOpen(tab == "Inventory")
	local spec = Screens.get(tab)
	if spec == nil then
		return
	end
	local already = shown[tab]
	if already then
		draw(already)
		return
	end
	local entry = openPanel(spec, screenGui)
	if spec.openIntent then
		ScreenController.request(spec.openIntent, {}, function(ok, err)
			if not ok and shown[tab] == entry and entry.body and dataOf[tab] == nil then
				entry.body.setMessage(`Sample data. {ScreenController.describe(spec.openIntent, err)}`, true)
			end
		end)
	end
end

function closeHub()
	hubOpen = false
	tabBar.Visible = false
	controllers.InventoryController.setSatchelOpen(false)
	for id, entry in shown do
		if entry.spec.group == "satchel" then
			closeSurface(id, true)
		end
	end
end

-- Public ------------------------------------------------------------------

local function openSurface(spec: any)
	local group = spec.group
	if group == "satchel" then
		openHub(spec.id)
	elseif group == "screen" then
		if hubOpen then
			closeHub()
		end
		for id, entry in shown do
			if entry.spec.group == "screen" and id ~= spec.id then
				closeSurface(id, true)
			end
		end
		local entry = shown[spec.id]
		local view = screenViews[spec.id]
		if entry then
			draw(entry)
		elseif view then
			entry = { spec = spec, view = view }
			shown[spec.id] = entry
			draw(entry)
		else
			openPanel(spec, screenGui)
		end
	elseif group == "popup" then
		local entry = shown[spec.id]
		if entry then
			draw(entry)
		else
			openPanel(spec, popupGui)
		end
	elseif group == "hud" then
		showHud(spec)
	elseif group == "moment" then
		local data = current(spec)
		ScreenController.moment(tostring(data.text), if data.sub ~= nil then tostring(data.sub) else nil)
	end
end

function ScreenController.open(id: string, data: any?)
	local spec = Screens.get(id)
	if spec == nil then
		warn(`ScreenController: no surface '{id}'`)
		return
	end
	if data ~= nil then
		dataOf[id] = data
	end
	openSurface(spec)
end

function ScreenController.set(id: string, data: any)
	local spec = Screens.get(id)
	if spec == nil then
		return
	end
	dataOf[id] = data
	if spec.group == "hud" then
		showHud(spec)
	elseif shown[id] then
		draw(shown[id])
	end
end

function ScreenController.close(id: string)
	local spec = Screens.get(id)
	if spec and spec.group == "satchel" and hubOpen and hubTab == id then
		closeHub()
	else
		closeSurface(id, false)
	end
end

function ScreenController.isOpen(id: string): boolean
	if id == "Inventory" then
		return hubOpen and hubTab == "Inventory"
	end
	return shown[id] ~= nil
end

function ScreenController.claimHud(id: string, paint: (any, boolean) -> ())
	local spec = Screens.get(id)
	assert(spec and spec.group == "hud", `ScreenController: '{id}' isn't a hud bit`)
	-- Its own name: reassigning `paint` here would make the wrapper call itself forever.
	local function show(data: any, isSample: boolean)
		claimShowing[id] = data ~= nil
		paint(data, isSample)
	end
	claimed[id] = show
	local entry = shown[id]
	if entry then
		shown[id] = nil
		local root = entry.root :: GuiObject
		root:Destroy()
	end
	if dataOf[id] ~= nil then
		show(dataOf[id], false)
	elseif CLAIMED_SAMPLES then
		show(spec.sample, true)
	else
		show(nil, false)
	end
end

function ScreenController.claimScreen(id: string, view: ScreenView): ScreenGui
	local spec = Screens.get(id)
	assert(spec and spec.group == "screen", `ScreenController: '{id}' isn't a screen`)
	assert(shown[id] == nil, `ScreenController: '{id}' is claimed while open`)
	screenViews[id] = view
	return screenGui
end

function ScreenController.dismiss(id: string)
	closeSurface(id, true)
end

function ScreenController.toggleSatchel(tab: string?)
	if hubOpen and (tab == nil or hubTab == tab) then
		closeHub()
	elseif hubOpen or not busy() then
		openHub(tab or hubTab)
	end
end

function ScreenController.handle(intent: string, fn: (any) -> (boolean?, string?))
	local info = Screens.intent(intent)
	assert(info and info.clientOnly, `ScreenController: '{intent}' isn't a button handled on this device`)
	clientHandlers[intent] = fn
end

local function onPush(kind: any, a: any, b: any, c: any)
	if kind == "result" then
		local callback = waiting[a]
		if callback ~= nil then
			waiting[a] = nil
			if callback then
				callback(b == true, c)
			end
		end
	elseif kind == "open" and type(a) == "string" and Screens.get(a) then
		ScreenController.open(a, if type(b) == "table" then b else nil)
	elseif kind == "set" and type(a) == "string" and type(b) == "table" and Screens.get(a) then
		ScreenController.set(a, b)
	elseif kind == "close" and type(a) == "string" and Screens.get(a) then
		ScreenController.close(a)
	elseif kind == "toast" then
		ScreenController.toast(tostring(a), if type(b) == "string" then b else nil)
	elseif kind == "moment" then
		ScreenController.moment(tostring(a), if b ~= nil then tostring(b) else nil)
	end
end

-- Lifecycle ---------------------------------------------------------------

local function build()
	hudGui = makeGui("HudBits", 4)
	screenGui = makeGui("Screens", 12)
	popupGui = makeGui("Popups", 13)
	confirmGui = makeGui("Confirm", 14)
	noticeGui = makeGui("Notices", 15)

	for place, where in PLACES do
		local anchor = Instance.new("Frame")
		anchor.Name = place
		anchor.BackgroundTransparency = 1
		anchor.Position = where[1]
		anchor.AnchorPoint = where[2]
		anchor.AutomaticSize = Enum.AutomaticSize.XY
		anchor.Size = UDim2.new()
		anchor.Parent = hudGui
		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 6)
		layout.HorizontalAlignment = where[3]
		layout.Parent = anchor
		anchors[place] = anchor
	end

	tabBar = Instance.new("Frame")
	tabBar.Name = "SatchelTabs"
	tabBar.BackgroundTransparency = 1
	tabBar.AnchorPoint = Vector2.new(0.5, 0)
	tabBar.Position = UDim2.new(0.5, 0, 0, 6)
	tabBar.AutomaticSize = Enum.AutomaticSize.X
	tabBar.Size = UDim2.fromOffset(0, 34)
	tabBar.Visible = false
	tabBar.Parent = screenGui
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Padding = UDim.new(0, 4)
	tabLayout.Parent = tabBar

	toastList = Instance.new("Frame")
	toastList.Name = "Toasts"
	toastList.BackgroundTransparency = 1
	toastList.AnchorPoint = Vector2.new(0.5, 0)
	toastList.Position = UDim2.new(0.5, 0, 0.26, 0) -- under the top hud bits and the boss bar
	toastList.AutomaticSize = Enum.AutomaticSize.XY
	toastList.Size = UDim2.new()
	toastList.Parent = noticeGui
	local toastLayout = Instance.new("UIListLayout")
	toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
	toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	toastLayout.Padding = UDim.new(0, 4)
	toastLayout.Parent = toastList

	-- (the SATCHEL button, phones' only way in, is the HUD's: Hud calls toggleSatchel)

	for i, spec in Screens.list do
		orderOf[spec.id] = i
	end
end

ScreenController.Needs = { "InventoryController" }

function ScreenController.init(registry)
	controllers = registry
	for _, problem in Screens.check() do
		warn(`[Screens] {problem}`)
	end
	-- built here (not parented) so another controller's start can already
	-- call open, set or toast
	build()
end

function ScreenController.start()

	clientHandlers["Compass.OpenMap"] = function()
		openHub("Map")
		return true
	end
	clientHandlers["TrackedQuest.OpenJournal"] = function()
		openHub("Journal")
		return true
	end

	-- the Inventory tab's own X closes the whole hub
	controllers.InventoryController.onSatchelClosed(function()
		if hubOpen and hubTab == "Inventory" then
			closeHub()
		end
	end)

	Net.listen("UiPush", onPush)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		local key = input.KeyCode
		local hubKey = key == Enum.KeyCode.Tab or key == Enum.KeyCode.ButtonSelect or SHORTCUTS[key] ~= nil
		if hubKey and not hubOpen and busy() then
			return
		end
		if key == Enum.KeyCode.Tab or key == Enum.KeyCode.ButtonSelect then
			if hubOpen then
				closeHub()
			else
				openHub(hubTab)
			end
		elseif SHORTCUTS[key] then
			local tab = SHORTCUTS[key]
			if hubOpen and hubTab == tab then
				closeHub()
			else
				openHub(tab)
			end
		end
	end)

	WorldLabels.start()

	-- In Studio the HUD's real pieces show their samples until a backend
	-- sends data (claimHud; user, 2026-12-03: "i dont see the HUD UI's
	-- stuff"). The hud bits the HUD plan keeps for later stay off; F6 "All
	-- HUD samples" shows them. Live servers show a bit only once it has data.

	if isDev then
		DevList.start({
			open = ScreenController.open,
			toast = ScreenController.toast,
			spawnWorld = function(id: string)
				local spec = Screens.get(id)
				if spec then
					WorldLabels.spawnSample(spec)
				end
			end,
			clearWorld = WorldLabels.clearSamples,
			toggleHud = function(id: string)
				local spec = Screens.get(id)
				if spec == nil then
					return
				end
				if shown[id] or claimShowing[id] then
					closeSurface(id, false)
				else
					showHud(spec)
				end
			end,
			hudSamplesShown = SHOW_HUD_SAMPLES,
			hudSamples = function(on: boolean)
				for _, spec in Screens.list do
					-- bits a backend already filled stay up either way
					-- the HUD's own pieces (claimHud) keep their samples either way
					if spec.group == "hud" and dataOf[spec.id] == nil and claimed[spec.id] == nil then
						if on then
							showHud(spec)
						else
							closeSurface(spec.id, false)
						end
					end
				end
			end,
			closeAll = function()
				if hubOpen then
					closeHub()
				end
				for id in shown do
					closeSurface(id, false)
				end
			end,
		})
	end

	local parent = localPlayer:WaitForChild("PlayerGui")
	for _, gui in { hudGui, screenGui, popupGui, confirmGui, noticeGui } do
		gui.Parent = parent
	end
end

return ScreenController
