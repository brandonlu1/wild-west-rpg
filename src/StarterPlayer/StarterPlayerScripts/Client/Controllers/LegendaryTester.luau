--[[
	LegendaryTester: a small panel for trying every Legendary (Brand) in turn.
	User, 2026-12-01: "build the ultimate abilities, and a UI hud or something
	to allow me to cycle through and test the different abilities".

	Shown only in Studio or to the game's owner (the server checks the same
	before it swaps: BrandService, remote BrandPick). It lists
	Tables.Brands.ORDER: PREV / NEXT (or the [ and ] keys) pick the Brand your
	character carries, then Q uses it as usual. \ hides or shows the panel.
	The name, kind and blurb shown are the Brand your character carries now
	(its "Brand" attribute), so it is right after respawns too.

	Built from Ui.Surfaces (panel, button), so its look is Ui.Skin's.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Net = require(ReplicatedStorage.Shared.Net)
local Ui = require(script.Parent.Parent.Ui)

local LegendaryTester = {}
LegendaryTester.Needs = {}

local localPlayer = Players.LocalPlayer
local C = Ui.Tokens.colour
local F = Ui.Tokens.font

local KIND_NAMES = {
	spin = "Spin",
	beam = "Beam",
	barrage = "Barrage",
	train = "Charge",
	lasso = "Catch",
	cards = "Domain",
	star = "Boomerang",
	dash = "Dash",
	kata = "Gun Kata",
	snipe = "Sniper",
	slug = "Blast",
	duel = "Duel",
	ink = "Ink Trap",
	ricochet = "Chain",
	lightsout = "Launch",
	buzzards = "Dive Bomb",
	iron = "Brand Stamp",
	gusher = "Oil Strike",
	telegraph = "Wire Trap",
	turret = "Summon",
	keg = "Explosive",
}

local gui: ScreenGui? = nil
local panel
local nameLabel: TextLabel
local kindLabel: TextLabel
local blurbLabel: TextLabel
local countLabel: TextLabel
local wanted: string? = nil -- the last key asked for, until the attribute catches up

local function allowed(): boolean
	return RunService:IsStudio() or localPlayer.UserId == game.CreatorId
end

local function current(): string?
	local character = localPlayer.Character
	local key = character and character:GetAttribute("Brand")
	return if typeof(key) == "string" then key else nil
end

local function indexOf(key: string?): number
	for i, k in Brands.ORDER do
		if k == key then
			return i
		end
	end
	return 0
end

local function label(parent: Instance, name: string, font: Font, size: number, colour: Color3, y: number, height: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextSize = size
	l.TextColor3 = colour
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.Position = UDim2.fromOffset(0, y)
	l.Size = UDim2.new(1, 0, 0, height)
	l.ZIndex = 3
	l.Parent = parent
	return l
end

local function refresh()
	if gui == nil then
		return
	end
	local key = wanted or current()
	local brand = key and Brands.get(key)
	local i = indexOf(key)
	if brand then
		nameLabel.Text = string.upper(brand.name)
		kindLabel.Text = string.upper((KIND_NAMES[brand.kind] or brand.kind) .. "  ·  " .. (brand.rarity or "Legendary"))
		blurbLabel.Text = brand.text or ""
	else
		nameLabel.Text = "NO BRAND"
		kindLabel.Text = ""
		blurbLabel.Text = "Pick one with NEXT."
	end
	countLabel.Text = if i > 0 then `{i} / {#Brands.ORDER}   ·   [ ]  to cycle   ·   Q to use` else `[ ]  to cycle   ·   Q to use`
end

local function pick(step: number)
	local i = indexOf(wanted or current())
	local n = #Brands.ORDER
	i = if i == 0 then (if step > 0 then 1 else n) else ((i - 1 + step) % n) + 1
	wanted = Brands.ORDER[i]
	Net.send("BrandPick", wanted)
	refresh()
end

local function build()
	local screen = Instance.new("ScreenGui")
	screen.Name = "LegendaryTester"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 20

	panel = Ui.Surfaces.panel(screen, { title = "Legendary Test", size = Vector2.new(380, 250) })
	panel.root.AnchorPoint = Vector2.new(1, 0.5)
	panel.root.Position = UDim2.new(1, -24, 0.42, 0)

	local content = panel.content
	nameLabel = label(content, "Name", F.title, 26, C.ink, 4, 32)
	kindLabel = label(content, "Kind", F.number, 14, C.leather, 36, 18)
	blurbLabel = label(content, "Blurb", F.body, 15, C.inkSoft, 58, 64)
	countLabel = label(content, "Count", F.body, 13, C.leather, 124, 18)

	local row = Instance.new("Frame")
	row.Name = "Buttons"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0.5, 1)
	row.Position = UDim2.new(0.5, 0, 1, 6)
	row.Size = UDim2.new(1, 0, 0, 46)
	row.ZIndex = 3
	row.Parent = content
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, 14)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row

	local prev = Ui.Surfaces.button(row, { text = "Prev", kind = "secondary", size = Vector2.new(130, 44), layoutOrder = 1 })
	local nextButton = Ui.Surfaces.button(row, { text = "Next", kind = "primary", size = Vector2.new(130, 44), layoutOrder = 2 })
	prev.Activated:Connect(function()
		pick(-1)
	end)
	nextButton.Activated:Connect(function()
		pick(1)
	end)
	panel.close.Activated:Connect(function()
		panel.root.Visible = false
	end)

	screen.Parent = localPlayer:WaitForChild("PlayerGui")
	gui = screen
end

function LegendaryTester.init(_registry) end

function LegendaryTester.start()
	if not allowed() then
		return
	end
	build()
	refresh()

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or gui == nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.LeftBracket then
			pick(-1)
		elseif input.KeyCode == Enum.KeyCode.RightBracket then
			pick(1)
		elseif input.KeyCode == Enum.KeyCode.BackSlash then
			panel.root.Visible = not panel.root.Visible
		end
	end)

	-- Follow the character's Brand: after a pick lands, after a respawn, or
	-- when the weapon stand changes it.
	local watching: RBXScriptConnection? = nil
	local function watch(character: Model)
		if watching then
			watching:Disconnect()
		end
		watching = character:GetAttributeChangedSignal("Brand"):Connect(function()
			if current() == wanted then
				wanted = nil
			end
			refresh()
		end)
		refresh()
	end
	if localPlayer.Character then
		watch(localPlayer.Character)
	end
	localPlayer.CharacterAdded:Connect(watch)
end

return LegendaryTester
