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
	  - the Satchel hub, drawn as the glass menu shell (Shell.luau): Tab, the
	    gamepad's View button or the HUD's menu buttons open it; B Inventory,
	    K Skills, J Quests, M Map; Q and E (LB and RB) move along the tabs. The
	    Inventory tab is InventoryController's page; every other tab draws its
	    placeholder in the glass look
	  - one screen at a time (p9): opening one closes the last; popups sit
	    above screens and close themselves when a button succeeds
	  - hud bits around the edges, each shown once the server sends its data
	  - toasts, moments, pick-ups, world events, the invites and the sell
	    confirm go to Notices (claimNotices, claimPopup), which draws every
	    popup over the HUD and decides when each shows
	  - every button sends its intent with the declared arguments and shows
	    the server's answer under the buttons ("No backend yet for ...")
	  - labels over tagged parts (WorldLabels) and, in Studio or for the
	    owner, a list of every surface with its sample data (F6, DevList)

	For other controllers:
	  ScreenController.open(id, data?)   show a surface (data or its sample)
	  ScreenController.set(id, data)     new data; redraws it if it shows
	  ScreenController.close(id)
	  ScreenController.isOpen(id)
	  ScreenController.toast(text, tone?, icon?)  tone "good" | "gift" | "bad" | nil
	  ScreenController.moment(moment)  a Shared/Notices/Words Moment (Words.levelUp...)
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
	  ScreenController.claimPage(id, view) -> Frame  the same for a Satchel
	      tab: the controller builds into the frame it gets back, in the menu
	      shell; view.show(data, isSample) when the tab opens and on new data,
	      view.hide() when it leaves (MapController)
	  ScreenController.claimNotices(view)  Notices draws toasts, moments and the
	      server's "pickup", "event" and "gain" pushes; view.intercept(tab)
	      answers Tab, B, the Inventory button (tab "Inventory") and M ("Map")
	      first, returning true when it used the press (tucked invites, an event)
	  ScreenController.claimPopup(id, view)  a popup a real controller draws
	      (Notices: the invites, SellConfirm): view.show(data, isSample) on open,
	      view.hide() when the server closes it; its answers are the view's to send
	  ScreenController.dismiss(id)  the player closed a claimed screen (its X,
	      Back): closes it and tells the server, as a panel's X does
	  ScreenController.toggleSatchel(tab?)  the HUD's menu buttons
	  ScreenController.keysFor(tab?) -> (key?, button?)  what opens the hub
	      (tab nil) or goes to a tab, for the HUD's key caps
	  ScreenController.isMenuOpen(), onMenu(fn(open))  the menu shell, so the
	      HUD can step aside while it's up

	Hud bits nobody claims stay hidden until data comes; F6 "All HUD samples"
	shows them in Studio.

	To build:
	  [ ] The real look (the polish board on the design canvas), per surface
	  [ ] Gamepad navigation (GuiService.SelectedObject) and B/Escape to close
	      the placeholder screens and popups (the menu shell has both)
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
local Shell = require(script.Shell)
local Window = require(script:FindFirstAncestor("Client").Ui.Glass.Window)
local WorldLabels = require(script.WorldLabels)

local ScreenController = {}

local Surfaces = Ui.Surfaces
local Tokens = Ui.Tokens
local C = Tokens.colour

local REQUEST_TIMEOUT = 30 -- a backend may wait on a DataStore or MarketplaceService
local SIZES = {
	screen = Vector2.new(600, 420),
	popup = Vector2.new(440, 280),
}
-- Each Satchel tab's icon in the glass atlas (Ui/GlassArt).
local TAB_ICONS = {
	Inventory = "inventory",
	Character = "character",
	Skills = "skills",
	Quests = "quests",
	Map = "map",
	Posse = "posse",
	Store = "store",
	Gazette = "gazette",
	Settings = "settings",
}
local NEW_TAB_ICON = "window" -- a tab added to Shared/Screens before it gets its own icon
local HUB_KEY = Enum.KeyCode.Tab -- opens and closes the hub at its last tab
local HUB_BUTTON = Enum.KeyCode.ButtonSelect -- the gamepad's View button does the same
local SHORTCUTS = {
	[Enum.KeyCode.B] = "Inventory",
	[Enum.KeyCode.K] = "Skills",
	[Enum.KeyCode.J] = "Quests",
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
export type NoticeSample = { name: string, run: () -> () }
export type NoticesView = {
	toast: (text: string, tone: string?, icon: string?) -> (),
	moment: (data: any) -> (),
	pickup: (item: string, count: number, overflowed: number?) -> (),
	event: (data: any) -> (),
	gain: (kind: string, amount: number) -> (),
	intercept: (tab: string) -> boolean,
	samples: { NoticeSample },
}
-- root: the placeholder's frame, hud box or menu page (page: a Satchel tab in the
-- shell); a claimed screen (view) has its own controller's
type Entry = { spec: any, root: GuiObject?, panel: any?, body: any?, view: ScreenView?, page: boolean? }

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
local popupViews: { [string]: ScreenView } = {} -- popups a real controller draws (claimPopup)
local notices: NoticesView? = nil -- the popups over the HUD (claimNotices)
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
local anchors: { [string]: Frame } = {}
local shell: Shell.Shell
local menuListeners: { (boolean) -> () } = {}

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

local function noticesView(): NoticesView
	local view = notices
	if view == nil then
		error("ScreenController: nothing has claimed the notices (Notices.init claims them)", 3)
	end
	return view
end

function ScreenController.toast(text: string, tone: string?, icon: string?)
	noticesView().toast(text, tone, icon)
end

function ScreenController.moment(moment: any)
	noticesView().moment(moment)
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
	local onPage = entry.page == true
	-- a menu page's title is the shell's, so the page says "sample" itself
	local title = if panel then panel.title elseif onPage then nil else root:FindFirstChild("Title")
	if title and title:IsA("TextLabel") then
		title.Text = string.upper(entry.spec.title .. (if isSample then " (sample)" else ""))
	end
	entry.body = Render.body(if panel then panel.content else root, entry.spec, data, {
		compact = panel == nil and not onPage,
		glass = onPage,
		sampleNote = onPage and isSample,
		keep = keep,
		scroll = scroll,
		devNote = if (panel or onPage) and isDev then `Opens: {entry.spec.opens}. Doc: {entry.spec.doc or "-"}` else nil,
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
	fit(panel.root, size, 60)
	local entry: Entry = { spec = spec, root = panel.root, panel = panel, body = nil }
	shown[spec.id] = entry
	panel.close.Activated:Connect(function()
		closeSurface(spec.id, true)
	end)
	draw(entry)
	return entry
end

-- A Satchel tab's page, in the menu shell's content area.
local function openPage(spec: any): Entry
	local view = screenViews[spec.id]
	if view then
		local claim: Entry = { spec = spec, view = view, page = true }
		shown[spec.id] = claim
		draw(claim)
		return claim
	end
	local page = Instance.new("Frame")
	page.Name = spec.id
	page.BackgroundTransparency = 1
	page.Size = UDim2.fromScale(1, 1)
	page.Parent = shell.content
	local entry: Entry = { spec = spec, root = page, page = true }
	shown[spec.id] = entry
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
	local popup = popupViews[id]
	if popup then
		popup.hide()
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

-- The Satchel hub: the glass menu shell -------------------------------------

local function tabList(): { Window.Tab }
	local out: { Window.Tab } = { { id = "Inventory", title = "Inventory", icon = TAB_ICONS.Inventory } }
	for _, spec in Screens.list do
		if spec.group == "satchel" and spec.inMenu ~= false then
			local icon = TAB_ICONS[spec.id]
			if icon == nil then
				warn(`[ScreenController] the Satchel tab '{spec.id}' has no icon in TAB_ICONS; it shows '{NEW_TAB_ICON}'`)
			end
			table.insert(out, { id = spec.id, title = spec.title, icon = icon or NEW_TAB_ICON })
		end
	end
	return out
end

local function tellMenu(open: boolean)
	for _, fn in menuListeners do
		task.spawn(fn, open)
	end
end

function openHub(tab: string)
	-- one screen at a time (p9): screens and other tabs close
	for id, entry in shown do
		local group = entry.spec.group
		if group == "screen" or (group == "satchel" and id ~= tab) then
			closeSurface(id, group == "screen")
		end
	end
	local wasOpen = hubOpen
	hubOpen = true
	hubTab = tab
	shell.show(tab)
	if not wasOpen then
		tellMenu(true)
	end
	controllers.InventoryController.setSatchelOpen(tab == "Inventory")
	local spec = Screens.get(tab)
	if spec == nil then
		return
	end
	local already = shown[tab]
	if already then
		draw(already)
		return
	end
	local entry = openPage(spec)
	if spec.openIntent then
		ScreenController.request(spec.openIntent, {}, function(ok, err)
			if ok or shown[tab] ~= entry or dataOf[tab] ~= nil then
				return
			end
			local words = ScreenController.describe(spec.openIntent, err)
			if entry.body then
				entry.body.setMessage(`Sample data. {words}`, true)
			else
				ScreenController.toast(words, "bad")
			end
		end)
	end
end

function closeHub()
	if not hubOpen then
		return
	end
	hubOpen = false
	shell.hide()
	controllers.InventoryController.setSatchelOpen(false)
	for id, entry in shown do
		if entry.spec.group == "satchel" then
			closeSurface(id, true)
		end
	end
	tellMenu(false)
end

-- Public ------------------------------------------------------------------

local function openSurface(spec: any)
	local group = spec.group
	if group == "satchel" then
		if spec.inMenu == false then
			warn(`[ScreenController] '{spec.id}' has no tab in the menu, so it can't be shown`)
			return
		end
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
		local view = popupViews[spec.id]
		local entry = shown[spec.id]
		if view then
			view.show(current(spec))
		elseif entry then
			draw(entry)
		else
			openPanel(spec, popupGui)
		end
	elseif group == "hud" then
		showHud(spec)
	elseif group == "moment" then
		ScreenController.moment((current(spec)))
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

-- A Satchel tab a real controller draws: it builds into the returned frame, in the shell's content area.
function ScreenController.claimPage(id: string, view: ScreenView): Frame
	local spec = Screens.get(id)
	assert(spec and spec.group == "satchel", `ScreenController: '{id}' isn't a Satchel tab`)
	assert(screenViews[id] == nil and shown[id] == nil, `ScreenController: '{id}' is claimed or open`)
	screenViews[id] = view
	local page = Instance.new("Frame")
	page.Name = id
	page.BackgroundTransparency = 1
	page.Size = UDim2.fromScale(1, 1)
	page.Visible = false
	page.Parent = shell.content
	return page
end

function ScreenController.claimNotices(view: NoticesView)
	assert(notices == nil, "ScreenController: the notices are claimed twice")
	notices = view
end

function ScreenController.claimPopup(id: string, view: ScreenView)
	local spec = Screens.get(id)
	assert(spec and spec.group == "popup", `ScreenController: '{id}' isn't a popup`)
	assert(popupViews[id] == nil and shown[id] == nil, `ScreenController: '{id}' is claimed or open`)
	popupViews[id] = view
end

function ScreenController.dismiss(id: string)
	closeSurface(id, true)
end

-- The keyboard key and gamepad button that open the hub (tab nil) or go straight to a tab,
-- for the HUD's key caps; nil where there is none.
function ScreenController.keysFor(tab: string?): (Enum.KeyCode?, Enum.KeyCode?)
	if tab == nil then
		return HUB_KEY, HUB_BUTTON
	end
	for key, shortcut in SHORTCUTS do
		if shortcut == tab then
			return key, nil
		end
	end
	return nil, nil
end

function ScreenController.isMenuOpen(): boolean
	return hubOpen
end

function ScreenController.onMenu(fn: (open: boolean) -> ())
	table.insert(menuListeners, fn)
end

function ScreenController.toggleSatchel(tab: string?)
	if not hubOpen and (tab == nil or tab == "Inventory") and noticesView().intercept("Inventory") then
		return -- it gave back the invites tucked into the Inventory button
	end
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
		ScreenController.toast(tostring(a), if type(b) == "string" then b else nil, if type(c) == "string" then c else nil)
	elseif kind == "moment" then
		ScreenController.moment(a)
	elseif kind == "pickup" and type(a) == "string" and type(b) == "number" and type(c) == "number" then
		noticesView().pickup(a, b, c)
	elseif kind == "event" and type(a) == "table" then
		noticesView().event(a)
	elseif kind == "gain" and type(a) == "string" and type(b) == "number" then
		noticesView().gain(a, b)
	else
		warn(`[ScreenController] a UiPush it can't read: {tostring(kind)}`)
	end
end

-- Lifecycle ---------------------------------------------------------------

local function build()
	hudGui = makeGui("HudBits", 4)
	screenGui = makeGui("Screens", 12)
	popupGui = makeGui("Popups", 13)
	confirmGui = makeGui("Confirm", 14)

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

	-- (the menu buttons, phones' only way in, are the HUD's: Hud calls toggleSatchel)
	shell = Shell.new()
	shell.setTabs(tabList())
	shell.onTab(function(id: string)
		if hubOpen then
			openHub(id)
		end
	end)
	shell.onClose(closeHub)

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
	controllers.InventoryController.mountSatchel(shell.content)
end

function ScreenController.start()

	clientHandlers["Compass.OpenMap"] = function()
		openHub("Map")
		return true
	end
	clientHandlers["TrackedQuest.OpenQuests"] = function()
		openHub("Quests")
		return true
	end

	Net.listen("UiPush", onPush)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		local key = input.KeyCode
		local toggle = key == HUB_KEY or key == HUB_BUTTON
		local asked = if toggle then "Inventory" else SHORTCUTS[key]
		if asked and not hubOpen and noticesView().intercept(asked) then
			return -- tucked invites came back, or M marked a world event
		end
		if (toggle or SHORTCUTS[key] ~= nil) and not hubOpen and busy() then
			return
		end
		if toggle then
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
			notices = noticesView().samples,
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
	for _, gui in { hudGui, screenGui, popupGui, confirmGui } do
		gui.Parent = parent
	end
	shell.attach(parent)
end

return ScreenController
