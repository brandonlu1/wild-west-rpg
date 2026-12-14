--[[
	MiningController: the timed swing at an ore vein (Services/World/Mining).
	Design doc p4: "each pan or swing asks for a well-timed tap; never
	auto-mining".

	A vein's prompt (G, d-pad right or a tap; E is the roll) asks the server
	for the pick (Services/World/Tools takes it out of the bag, or says why
	not) and the server opens this player's bar (MiningBar 'open': its start,
	seed and window share; Shared/Mining/SwingBar). Once the character's Tool
	attribute says the pick is in the hands (within PICK_WAIT), the bar shows
	low in the middle of the screen: a needle sweeps across it and back, and a
	swing while the needle is in the gold window is good. Swing with the big
	button (phones), the prompt's key again, or a click. Each swing plays the
	pick swing (ToolController draws the pick), shows the likely verdict at
	once and sends MiningSwing (seed, swing number, press time); the window
	moves after every swing. The server judges each swing by the same bar and
	answers (MiningBar 'judged'); a verdict it overrules changes quietly.
	The pips show the vein's good hits (its Hits attribute, shared by
	everyone mining it), as many as this player needs (Hard Rock needs one
	fewer, from the Player attribute the server sets). Sure Swing's wider
	window comes with the bar. The bar closes when the vein breaks (BrokeAt),
	when you walk LEAVE studs off, when the pick leaves the hands (put away, a
	gun drawn), when a Mining skill changes, or on Close.

	Architecture: the world (device side).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Movement.Config)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local MiningSkills = require(ReplicatedStorage.Shared.Progression.MiningSkills)
local Net = require(ReplicatedStorage.Shared.Net)
local SwingBar = require(ReplicatedStorage.Shared.Mining.SwingBar)
local ToolRules = require(ReplicatedStorage.Shared.Tools.Rules)
local Ui = require(script.Parent.Parent.Ui)

local C = Ui.Tokens.colour
local F = Ui.Tokens.font
local S = Ui.Tokens.size

local MiningController = {}

MiningController.Needs = {}

local TAG = "OreVein"
local LEAVE = 16 -- studs from the vein before the bar closes
local BAR_WIDTH = 320
local PICK_WAIT = 2 -- seconds the bar waits for the server to put the pick in the hands

local player = Players.LocalPlayer

type Open = {
	vein: Model,
	gui: ScreenGui,
	needle: Frame,
	window: Frame,
	pips: { Frame },
	verdict: TextLabel,
	bar: SwingBar.Bar, -- the server's
	swings: number, -- sent so far in this bar
	connections: { RBXScriptConnection },
}

-- A bar the server opened, waiting for the pick to reach the hands.
type Waiting = { vein: Model, ore: string, bar: SwingBar.Bar, swings: number, untilAt: number }

local open: Open? = nil
local waiting: Waiting? = nil
local lastBar = { seed = -1, swings = 0 } -- the last bar's count outlives a close, for a reopen of it
local lastSwingAt = -math.huge -- os.clock(); paced across bars, as the server paces them
local swingTrack: AnimationTrack? = nil
local swingAnimator: Animator? = nil

local function frame(props: { [string]: any }): Frame
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	for k, v in props do
		(f :: any)[k] = v
	end
	return f
end

local function corner(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, S.corner)
	c.Parent = parent
end

local function needleShare(state: Open): number
	return SwingBar.needle(state.bar.startedAt, Workspace:GetServerTimeNow())
end

-- The window and its place for the next swing, as the server will judge it.
local function placeWindow(state: Open)
	local bar = state.bar
	state.window.Size = UDim2.fromScale(bar.share, 1)
	state.window.Position = UDim2.fromScale(SwingBar.window(bar.seed, state.swings + 1, bar.share), 0)
end

local function showVerdict(state: Open, good: boolean)
	state.verdict.Text = if good then "Good!" else "Missed"
	state.verdict.TextColor3 = if good then C.heal else C.ember
end

local function countSwings(state: Open)
	lastBar.seed = state.bar.seed
	lastBar.swings = state.swings
end

local function showHits(state: Open)
	local hits = state.vein:GetAttribute("Hits")
	local count = if typeof(hits) == "number" then hits else 0
	for k, pip in state.pips do
		pip.BackgroundColor3 = if k <= count then C.sun else C.inkSoft
	end
end

local function playSwing()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator == nil then
		return
	end
	if swingTrack == nil or swingAnimator ~= animator then
		local animation = Instance.new("Animation")
		animation.AnimationId = "rbxassetid://" .. Config.Library.pickSwing.id
		swingTrack = animator:LoadAnimation(animation)
		swingTrack.Looped = false
		swingTrack.Priority = Enum.AnimationPriority.Action
		swingAnimator = animator
	end
	(swingTrack :: AnimationTrack):Play(0.05)
end

local function pickInHands(): boolean
	local character = player.Character
	return character ~= nil and ToolRules.held(character) == ToolRules.PICK
end

local function close()
	local state = open
	if state == nil then
		return
	end
	open = nil
	for _, c in state.connections do
		c:Disconnect()
	end
	state.gui:Destroy()
end

local function swing()
	local state = open
	if state == nil then
		return
	end
	local now = os.clock()
	if now - lastSwingAt < SwingBar.SWING_SECONDS then
		return
	end
	lastSwingAt = now
	local pressedAt = Workspace:GetServerTimeNow()
	state.swings += 1
	countSwings(state)
	Net.send("MiningSwing", state.bar.seed, state.swings, pressedAt)
	playSwing()
	showVerdict(state, SwingBar.isGood(state.bar, state.swings, pressedAt))
	placeWindow(state)
end

local function build(vein: Model, ore: string, bar: SwingBar.Bar, swings: number): Open
	local gui = Instance.new("ScreenGui")
	gui.Name = "Mining"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	local panel = frame({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -200), Size = UDim2.fromOffset(BAR_WIDTH + 40, 176), BackgroundColor3 = C.ink })
	corner(panel)
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.brass
	stroke.Thickness = S.ink
	stroke.Parent = panel
	panel.Parent = gui

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(20, 10)
	title.Size = UDim2.new(1, -110, 0, 24)
	title.FontFace = F.heading
	title.TextSize = S.text.heading
	title.TextColor3 = C.textOnInk
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = if Items[ore] then Items[ore].name else "Ore vein"
	title.Parent = panel

	local verdict = Instance.new("TextLabel")
	verdict.BackgroundTransparency = 1
	verdict.AnchorPoint = Vector2.new(1, 0)
	verdict.Position = UDim2.new(1, -20, 0, 10)
	verdict.Size = UDim2.fromOffset(90, 24)
	verdict.FontFace = F.number
	verdict.TextSize = S.text.body
	verdict.TextXAlignment = Enum.TextXAlignment.Right
	verdict.Text = ""
	verdict.Parent = panel

	local track = frame({ Position = UDim2.fromOffset(20, 44), Size = UDim2.fromOffset(BAR_WIDTH, 20), BackgroundColor3 = C.inkSoft, ClipsDescendants = true })
	corner(track)
	track.Parent = panel
	local window = frame({ BackgroundColor3 = C.sun })
	window.Parent = track
	local needle = frame({ AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.new(0, 4, 1, 0), BackgroundColor3 = C.textOnInk })
	needle.Parent = track

	local pips = {}
	for k = 1, MiningSkills.goodHits(ore, MiningSkills.bonus(player, MiningSkills.FEWER_ATTRIBUTE)) do
		local pip = frame({ Position = UDim2.fromOffset(20 + (k - 1) * 22, 72), Size = UDim2.fromOffset(16, 8), BackgroundColor3 = C.inkSoft })
		corner(pip)
		pip.Parent = panel
		table.insert(pips, pip)
	end

	local swingButton = Instance.new("TextButton")
	swingButton.Name = "Swing"
	swingButton.Position = UDim2.fromOffset(20, 92)
	swingButton.Size = UDim2.fromOffset(BAR_WIDTH - 96, S.touch)
	swingButton.BackgroundColor3 = C.brass
	swingButton.AutoButtonColor = true
	swingButton.FontFace = F.number
	swingButton.TextSize = S.text.heading
	swingButton.TextColor3 = C.ink
	swingButton.Text = "Swing"
	corner(swingButton)
	swingButton.Parent = panel

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "Close"
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -20, 0, 92)
	closeButton.Size = UDim2.fromOffset(84, S.touch)
	closeButton.BackgroundColor3 = C.inkSoft
	closeButton.FontFace = F.body
	closeButton.TextSize = S.text.body
	closeButton.TextColor3 = C.textOnInk
	closeButton.Text = "Close"
	corner(closeButton)
	closeButton.Parent = panel

	local state: Open = {
		vein = vein,
		gui = gui,
		needle = needle,
		window = window,
		pips = pips,
		verdict = verdict,
		bar = bar,
		swings = swings,
		connections = {},
	}
	countSwings(state)
	placeWindow(state)
	showHits(state)
	table.insert(state.connections, swingButton.Activated:Connect(swing))
	table.insert(state.connections, closeButton.Activated:Connect(close))
	table.insert(state.connections, vein:GetAttributeChangedSignal("Hits"):Connect(function()
		showHits(state)
	end))
	-- A respec or undo while the bar is open: close it, so the window and pips are never stale.
	for _, attribute in MiningSkills.ATTRIBUTES do
		table.insert(state.connections, player:GetAttributeChangedSignal(attribute):Connect(close))
	end
	table.insert(state.connections, vein:GetAttributeChangedSignal("BrokeAt"):Connect(function()
		if vein:GetAttribute("BrokeAt") ~= nil then
			close()
		end
	end))
	gui.Parent = player:WaitForChild("PlayerGui")
	return state
end

local function step()
	local pending = waiting
	if pending then
		if pending.vein:GetAttribute("BrokeAt") ~= nil then
			waiting = nil -- broken by someone else meanwhile
		elseif pickInHands() then
			waiting = nil
			close()
			open = build(pending.vein, pending.ore, pending.bar, pending.swings)
		elseif os.clock() > pending.untilAt then
			waiting = nil -- the server said no (and told the player why)
		end
	end
	local state = open
	if state == nil then
		return
	end
	state.needle.Position = UDim2.fromScale(needleShare(state), 0)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local rock = state.vein.PrimaryPart
	if root == nil or rock == nil or not state.vein:IsDescendantOf(workspace) or (root.Position - rock.Position).Magnitude > LEAVE or not pickInHands() then
		close()
	end
end

local function veinOf(prompt: ProximityPrompt): Model?
	local model = prompt:FindFirstAncestorOfClass("Model")
	if model and CollectionService:HasTag(model, TAG) then
		return model
	end
	return nil
end

-- The server opened this player's bar at a vein, or sent it again.
local function onOpen(vein: Instance?, seed: number, startedAt: number, share: number, swings: number)
	if typeof(vein) ~= "Instance" or not vein:IsA("Model") then
		return -- not streamed in on this device
	end
	local bar: SwingBar.Bar = { startedAt = startedAt, seed = seed, share = share }
	-- The same bar again: swings still on their way put this device ahead of the server's count.
	local count = if lastBar.seed == seed then math.max(lastBar.swings, swings) else swings
	local state = open
	if state and state.vein == vein then
		if state.bar.seed ~= seed then -- a fresh bar (the count was out of step): take it as it is
			state.bar = bar
			state.swings = count
			countSwings(state)
			placeWindow(state)
		end
		return
	end
	local ore = vein:GetAttribute("Ore")
	if typeof(ore) ~= "string" then
		warn(`[MiningController] {vein:GetFullName()} has no Ore attribute; the bar can't open`)
		return
	end
	waiting = { vein = vein, ore = ore, bar = bar, swings = count, untilAt = os.clock() + PICK_WAIT }
end

-- The server's verdict; only the latest swing's is on screen.
local function onJudged(seed: number, swing: number, good: boolean)
	local state = open
	if state and state.bar.seed == seed and state.swings == swing then
		showVerdict(state, good)
	end
end

function MiningController.init(_registry) end

function MiningController.start()
	ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
		if who ~= player then
			return
		end
		local vein = veinOf(prompt)
		if vein == nil then
			return
		end
		if open and open.vein == vein then
			swing() -- the prompt's key again is a swing
		end
		-- Otherwise the server answers the prompt with MiningBar 'open'.
	end)
	Net.listen("MiningBar", function(op: string, ...)
		if op == "open" then
			onOpen(...)
		elseif op == "judged" then
			onJudged(...)
		end
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and open and input.UserInputType == Enum.UserInputType.MouseButton1 then
			swing()
		end
	end)
	RunService.RenderStepped:Connect(step)
	player.CharacterRemoving:Connect(function()
		waiting = nil
		close()
	end)
end

return MiningController
