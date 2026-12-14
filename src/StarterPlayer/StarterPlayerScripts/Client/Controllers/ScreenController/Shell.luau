--!strict
--[[
	Shell: the Satchel hub's glass window, the menu shell (style A of the
	menu canvas). A private part of ScreenController, which decides what
	each tab shows.

	  Shell.new() -> shell  built, not yet on screen; doesn't yield
	  shell.attach(playerGui)  puts it in the PlayerGui and its keys on the player
	  shell.setTabs({ {id, title, icon} })
	  shell.show(tab)     opens it (dim, camera blur, the window pops in) or
	                      moves to the tab
	  shell.hide()
	  shell.isOpen()
	  shell.content       the page area; each tab's page goes in here
	  shell.onTab(fn(id)) a tab was clicked, or Q/E (LB/RB, the arrow keys)
	                      moved along the row
	  shell.onClose(fn()) the close button, the gamepad's B, or Roblox's menu

	While it's open, a higher-priority InputContext that sinks takes the
	game's own keys (Movement's PlayContext, which also lives on the player),
	so Q and E change tabs instead of casting the Brand. The world's prompts,
	also on E, are off meanwhile (Ui/PromptGate). A full-screen catcher under the window
	takes clicks, so a click beside the window doesn't fire the gun, and
	frees the mouse (Modal) while aiming holds it in the middle. The blur is
	a BlurEffect on the camera; Lighting is never touched.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Movement = require(ReplicatedStorage.Shared.Movement)
local PromptGate = require(script:FindFirstAncestor("Client").Ui.PromptGate)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Window = require(script:FindFirstAncestor("Client").Ui.Glass.Window)

local Shell = {}

local Glass = Ui.Glass
local Core = Glass.Core
local HudLayout = Ui.HudLayout
local C = Glass.C

local DISPLAY_ORDER = 11 -- over the HUD (4), under screens, popups and notices (12 and up)
local PRIORITY_ABOVE_PLAY = 1000 -- the menu's keys win over the game's PlayContext
local OPEN_FROM = 0.95
local CLOSE_TO = 0.97

type Geometry = Window.Geometry & { at: Vector2, blur: number }

local GEOMETRY: { [string]: Geometry } = {
	pc = {
		at = Vector2.new(160, 100),
		size = Vector2.new(1600, 880),
		pad = 48,
		radius = 40,
		controlRadius = 14,
		tab = { w = 104, h = 72, gap = 6, top = 20 },
		labels = true,
		icon = 26,
		labelSize = 12,
		close = 52,
		closeGap = 28,
		keys = { keyboard = 30, gamepad = 42, h = 30, gap = 12, text = 14 },
		lineY = 108,
		contentTop = 136,
		contentBottom = 44,
		folds = Vector2.new(380, 260),
		edge = 10,
		twinkle = { x = 30, y = 30, size = 36 },
		star = 35,
		starGap = 14,
		titleSize = 34,
		marker = 32,
		markerGap = 24,
		blur = 14,
	},
	phone = {
		at = Vector2.new(48, 56),
		size = Vector2.new(748, 322),
		pad = 14,
		radius = 26,
		controlRadius = 12,
		tab = { w = 52, h = 44, gap = 4, top = 6 },
		labels = false,
		icon = 22,
		labelSize = 0,
		close = 44,
		closeGap = 10,
		keys = nil,
		lineY = 58,
		contentTop = 70,
		contentBottom = 12,
		folds = Vector2.new(210, 140),
		edge = 7,
		twinkle = { x = 18, y = 18, size = 24 },
		star = 21,
		starGap = 8,
		titleSize = 17,
		marker = 23,
		markerGap = 17,
		blur = 10,
	},
}

export type Shell = {
	content: Frame,
	attach: (playerGui: Instance) -> (),
	setTabs: (tabs: { Window.Tab }) -> (),
	show: (tab: string) -> (),
	hide: () -> (),
	isOpen: () -> boolean,
	onTab: (fn: (id: string) -> ()) -> (),
	onClose: (fn: () -> ()) -> (),
}

local function keyMode(): string
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Gamepad then
		return "gamepad"
	elseif preferred == Enum.PreferredInput.Touch then
		return "none"
	end
	return "keyboard"
end

-- The menu's keys, and every other key the game binds (but Jump) doing nothing while open.
local function buildInput(previous: () -> (), next: () -> (), close: () -> ()): InputContext
	local context = Instance.new("InputContext")
	context.Name = "MenuContext"
	context.Priority = Movement.Config.Input.priority + PRIORITY_ABOVE_PLAY
	context.Sink = true
	context.Enabled = false
	local taken: { Enum.KeyCode } = {}
	local function action(name: string, keys: { Enum.KeyCode }, pressed: (() -> ())?)
		local a = Instance.new("InputAction")
		a.Name = name
		a.Type = Enum.InputActionType.Bool
		for i, key in keys do
			local binding = Instance.new("InputBinding")
			binding.Name = `{name}{i}`
			binding.KeyCode = key
			binding.Parent = a
			table.insert(taken, key)
		end
		if pressed then
			a.Pressed:Connect(pressed)
		end
		a.Parent = context
	end
	action("Previous", { Enum.KeyCode.Q, Enum.KeyCode.Left, Enum.KeyCode.ButtonL1 }, previous)
	action("Next", { Enum.KeyCode.E, Enum.KeyCode.Right, Enum.KeyCode.ButtonR1 }, next)
	action("Close", { Enum.KeyCode.ButtonB }, close)
	local blocked: { Enum.KeyCode } = {}
	for name, keys in Movement.Config.Input.actions do
		if name ~= "Jump" then
			for _, key in { keys.keyboard, keys.gamepad } do
				local mouse = key == Enum.KeyCode.MouseLeftButton or key == Enum.KeyCode.MouseRightButton
				if key and not mouse and not table.find(taken, key) and not table.find(blocked, key) then
					table.insert(blocked, key)
				end
			end
		end
	end
	action("Block", blocked, nil)
	return context
end

function Shell.new(): Shell
	local layout = HudLayout.current()
	local geometry = GEOMETRY[layout.name]
	assert(geometry, `Shell: no window geometry for '{layout.name}'`)

	local gui = Instance.new("ScreenGui")
	gui.Name = "MenuShell"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = DISPLAY_ORDER
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.IgnoreGuiInset = true
	gui.Enabled = false

	-- The dim: a vignette over the world, and the catcher that takes stray clicks.
	local catcher = Instance.new("TextButton")
	catcher.Name = "Dim"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Size = UDim2.fromScale(1, 1)
	catcher.Modal = true
	catcher.Parent = gui
	local vignette = Core.atlasImage(catcher, "Vignette", Core.Art.vignette, 1)
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.ImageColor3 = C.night
	vignette.ImageTransparency = 1

	local group = HudLayout.group(gui, "centre", layout)
	group.ZIndex = 2
	local window = Glass.window(group, geometry)
	window.root.Position = UDim2.fromOffset(geometry.at.X + geometry.size.X / 2, geometry.at.Y + geometry.size.Y / 2)
	window.close.Modal = true
	local pop = Instance.new("UIScale")
	pop.Parent = window.root
	local fader = Core.fader(window.root, window.content)
	local alpha = Instance.new("NumberValue")
	alpha.Value = 1
	alpha.Changed:Connect(function(v: number)
		fader.set(v)
	end)

	local blur = Instance.new("BlurEffect")
	blur.Name = "MenuBlur"
	blur.Size = 0
	blur.Enabled = false

	local open = false
	local turn = 0 -- counts opens and closes, so a delay left from an earlier one does nothing
	local tabs: { Window.Tab } = {}
	local current: string? = nil
	local tabListeners: { (string) -> () } = {}
	local closeListeners: { () -> () } = {}
	local stepper: RBXScriptConnection? = nil

	local function requestClose()
		if open then
			for _, fn in closeListeners do
				task.spawn(fn)
			end
		end
	end

	local function move(delta: number)
		-- Q, E and the arrows belong to a text box while the player is typing in one.
		if not open or #tabs == 0 or UserInputService:GetFocusedTextBox() then
			return
		end
		local index = 1
		for i, t in tabs do
			if t.id == current then
				index = i
			end
		end
		local id = tabs[(index - 1 + delta) % #tabs + 1].id
		for _, fn in tabListeners do
			task.spawn(fn, id)
		end
	end

	local context = buildInput(function()
		move(-1)
	end, function()
		move(1)
	end, requestClose)

	window.setKeys(keyMode())
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		window.setKeys(keyMode())
	end)
	window.onTab(function(id: string)
		for _, fn in tabListeners do
			task.spawn(fn, id)
		end
	end)
	window.close.Activated:Connect(requestClose)
	GuiService.MenuOpened:Connect(requestClose)

	local function show(tab: string)
		if open then
			window.select(tab, tab ~= current)
			current = tab
			return
		end
		open = true
		turn += 1
		local myTurn = turn
		current = tab
		-- Whole again before the looks are measured: a close may be part way.
		fader.set(1)
		window.select(tab, false)
		gui.Enabled = true
		context.Enabled = true
		PromptGate.hold("Menu")
		window.content.Visible = false
		fader.snapshot()
		fader.set(0)
		alpha.Value = 0
		pop.Scale = OPEN_FROM
		Core.tween(pop, Core.OPEN, { Scale = 1 })
		Core.tween(alpha, Core.OPEN, { Value = 1 })
		Core.tween(vignette, TweenInfo.new(Core.T.dim), { ImageTransparency = 0 })
		local camera = Workspace.CurrentCamera
		if camera then
			blur.Parent = camera
			blur.Enabled = true
			Core.tween(blur, TweenInfo.new(Core.T.dim), { Size = geometry.blur })
		end
		task.delay(Core.T.open, function()
			if turn == myTurn then
				window.content.Visible = true
			end
		end)
		if stepper == nil then
			stepper = RunService.RenderStepped:Connect(function()
				window.step(os.clock())
			end)
		end
	end

	local function hide()
		if not open then
			return
		end
		open = false
		turn += 1
		local myTurn = turn
		context.Enabled = false
		PromptGate.release("Menu")
		window.content.Visible = false
		if alpha.Value >= 1 then
			fader.snapshot() -- the looks may have changed while open; never mid-fade
		end
		Core.tween(alpha, Core.CLOSE, { Value = 0 }) -- from wherever an opening got to
		Core.tween(pop, Core.CLOSE, { Scale = CLOSE_TO })
		Core.tween(vignette, Core.CLOSE, { ImageTransparency = 1 })
		Core.tween(blur, Core.CLOSE, { Size = 0 })
		task.delay(Core.T.close, function()
			if turn ~= myTurn then
				return -- opened again while it was closing
			end
			gui.Enabled = false
			blur.Enabled = false
			local s = stepper
			if s then
				s:Disconnect()
				stepper = nil
			end
		end)
	end

	return {
		content = window.content,
		attach = function(playerGui: Instance)
			gui.Parent = playerGui
			context.Parent = Players.LocalPlayer
		end,
		setTabs = function(list: { Window.Tab })
			tabs = list
			window.setTabs(list)
			if current then
				window.select(current, false)
			end
		end,
		show = show,
		hide = hide,
		isOpen = function()
			return open
		end,
		onTab = function(fn: (string) -> ())
			table.insert(tabListeners, fn)
		end,
		onClose = function(fn: () -> ())
			table.insert(closeListeners, fn)
		end,
	}
end

return Shell
