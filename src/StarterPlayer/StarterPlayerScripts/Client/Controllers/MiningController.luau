--[[
	MiningController: the timed swing at an ore vein (Services/World/Mining).
	Design doc p4: "each pan or swing asks for a well-timed tap; never
	auto-mining".

	A vein's prompt (E, a click or a tap) opens a bar low in the middle of the
	screen: a needle sweeps across it and back, and a swing while the needle
	is in the gold window is good. Swing with the big button (phones), E
	again, or a click. Each swing plays the pick swing with a pick in the hand
	and sends MiningSwing (vein, good); the window moves after every swing.
	The pips show the vein's good hits (its Hits attribute, shared by
	everyone mining it), as many as this player needs (Hard Rock needs one
	fewer); Sure Swing widens the gold window (Shared/Progression/MiningSkills,
	from the Player attributes the server sets). The bar closes when the vein breaks (BrokeAt), when
	you walk LEAVE studs off, or on Close. The server checks and pays.

	Architecture: the world (device side).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local BoxProp = require(ReplicatedStorage.Shared.Util.BoxProp)
local Config = require(ReplicatedStorage.Shared.Movement.Config)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local MiningSkills = require(ReplicatedStorage.Shared.Progression.MiningSkills)
local Net = require(ReplicatedStorage.Shared.Net)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local Ui = require(script.Parent.Parent.Ui)

local C = Ui.Tokens.colour
local F = Ui.Tokens.font
local S = Ui.Tokens.size

local MiningController = {}

MiningController.Needs = {}

local TAG = "OreVein"
local PERIOD = 1.3 -- seconds for the needle to cross the bar and come back
local WINDOW = 0.2 -- the gold window's share of the bar, before Sure Swing
local SWING_SECONDS = 0.75 -- the server's pace limit
local LEAVE = 16 -- studs from the vein before the bar closes
local BAR_WIDTH = 320

local player = Players.LocalPlayer

type Open = {
	vein: Model,
	gui: ScreenGui,
	needle: Frame,
	window: Frame,
	pips: { Frame },
	verdict: TextLabel,
	windowAt: number,
	windowShare: number, -- the gold window's share of the bar (Sure Swing widens it)
	startedAt: number,
	lastSwing: number,
	pick: Model?,
	connections: { RBXScriptConnection },
}

local open: Open? = nil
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
	local t = (os.clock() - state.startedAt) / PERIOD
	return 0.5 - 0.5 * math.cos(2 * math.pi * t)
end

local function moveWindow(state: Open)
	state.windowAt = math.random() * (1 - state.windowShare)
	state.window.Position = UDim2.fromScale(state.windowAt, 0)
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

-- The test kit's pick, welded into the right hand while mining (this device only).
local function holdPick(): Model?
	local character = player.Character
	local hand = character and character:FindFirstChild("RightHand")
	if hand == nil or not hand:IsA("BasePart") then
		return nil
	end
	local grip = hand:FindFirstChild("RightGripAttachment")
	local gripFrame = if grip and grip:IsA("Attachment") then grip.WorldCFrame else hand.CFrame
	local pick = BoxProp.build("MiningPick", TestKit.props.pick)
	pick:PivotTo(gripFrame)
	for _, p in pick:GetDescendants() do
		if p:IsA("BasePart") then
			p.CanCollide = false
			p.CanQuery = false
			p.Massless = true
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hand
			weld.Part1 = p
			weld.Parent = p
			p.Anchored = false
		end
	end
	pick.Parent = character
	return pick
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
	if state.pick then
		state.pick:Destroy()
	end
	state.gui:Destroy()
end

local function swing()
	local state = open
	if state == nil then
		return
	end
	local now = os.clock()
	if now - state.lastSwing < SWING_SECONDS then
		return
	end
	state.lastSwing = now
	local at = needleShare(state)
	local good = at >= state.windowAt and at <= state.windowAt + state.windowShare
	Net.send("MiningSwing", state.vein, good)
	playSwing()
	state.verdict.Text = if good then "Good!" else "Missed"
	state.verdict.TextColor3 = if good then C.heal else C.ember
	moveWindow(state)
end

-- One of the swinger's Mining tree bonuses, set by the server (MiningSkills).
local function bonus(attribute: string): number
	local value = player:GetAttribute(attribute)
	return if typeof(value) == "number" then value else 0
end

local function build(vein: Model, ore: string): Open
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

	local bar = frame({ Position = UDim2.fromOffset(20, 44), Size = UDim2.fromOffset(BAR_WIDTH, 20), BackgroundColor3 = C.inkSoft, ClipsDescendants = true })
	corner(bar)
	bar.Parent = panel
	local windowShare = MiningSkills.window(WINDOW, bonus(MiningSkills.WINDOW_ATTRIBUTE))
	local window = frame({ Size = UDim2.fromScale(windowShare, 1), BackgroundColor3 = C.sun })
	window.Parent = bar
	local needle = frame({ AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.new(0, 4, 1, 0), BackgroundColor3 = C.textOnInk })
	needle.Parent = bar

	local pips = {}
	for k = 1, MiningSkills.goodHits(ore, bonus(MiningSkills.FEWER_ATTRIBUTE)) do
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
		windowAt = 0,
		windowShare = windowShare,
		startedAt = os.clock(),
		lastSwing = 0,
		pick = holdPick(),
		connections = {},
	}
	moveWindow(state)
	showHits(state)
	table.insert(state.connections, swingButton.Activated:Connect(swing))
	table.insert(state.connections, closeButton.Activated:Connect(close))
	table.insert(state.connections, vein:GetAttributeChangedSignal("Hits"):Connect(function()
		showHits(state)
	end))
	-- A respec or undo while the bar is open: close it, so the window and pips are never stale.
	for _, attribute in { MiningSkills.WINDOW_ATTRIBUTE, MiningSkills.FEWER_ATTRIBUTE } do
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
	local state = open
	if state == nil then
		return
	end
	state.needle.Position = UDim2.fromScale(needleShare(state), 0)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local rock = state.vein.PrimaryPart
	if root == nil or rock == nil or not state.vein:IsDescendantOf(workspace) or (root.Position - rock.Position).Magnitude > LEAVE then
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
			swing() -- E again is a swing
			return
		end
		local ore = vein:GetAttribute("Ore")
		if typeof(ore) ~= "string" then
			warn(`[MiningController] {vein:GetFullName()} has no Ore attribute; the bar can't open`)
			return
		end
		close()
		open = build(vein, ore)
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and open and input.UserInputType == Enum.UserInputType.MouseButton1 then
			swing()
		end
	end)
	RunService.RenderStepped:Connect(step)
	player.CharacterRemoving:Connect(close)
end

return MiningController
