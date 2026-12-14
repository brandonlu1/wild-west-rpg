--!strict
--[[
	Kit: what the HUD's parts share: number formats, icon names, the slot
	type, input buttons and the hover name tag. A private part of Hud.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Tokens = require(UiFolder.Tokens)

local Kit = {}

local C = Core.C
local F = Core.F

local METRES_PER_STUD = 0.28 -- Roblox's own conversion
local FINE_METRES = 100 -- distances under this show to the metre, longer ones to ten
local SHORT_FROM = 100000 -- money from here on shows as 123K, 1.2M
local INPUT_WAIT = 30 -- seconds to wait for the server to build the player's inputs
-- Names the game uses for a picture the atlas has under another name.
local ICON_ALIASES = { pistol = "revolver", pistols = "revolver" }

local TAG_HEIGHT = 26
local TAG_TEXT = 13
local TAG_PAD = 10
local TAG_GAP = 10 -- px between the hovered thing and its tag

-- One hotbar slot or pad button, as Hud.slot returns it.
export type Slot = {
	button: GuiButton,
	setVisible: (on: boolean) -> (),
	setName: (name: string) -> (), -- the hover tag's words (pad buttons keep their own word)
	setIcon: (name: string?) -> (), -- a GlassArt icon; nil or a name it lacks shows the slot's own
	setRarity: (rarity: string?) -> (), -- shown with the name in the hover tag
	setLit: (on: boolean) -> (), -- in use: items gold, moves steel
	setCooldown: (left: number, total: number) -> (), -- seconds; 0 left is ready
}

export type Side = "items" | "moves"
export type Tint = "silver" | "steel"

export type SlotSpec = {
	name: string,
	icon: string?, -- its GlassArt icon (default "tool" for items, "brand" for moves)
	key: string?, -- the key cap when the slot has no action (keyboards only)
	order: number,
	side: Side, -- items left of the divider, moves right of it (pad buttons on phones)
	tint: Tint?, -- the icon's colour at rest (default silver)
	action: string?, -- the input action it shows the keys of and presses when tapped or clicked
}

-- 12500 -> "12,500".
function Kit.commas(n: number): string
	if n < 0 then
		return "-" .. Kit.commas(-n)
	end
	local digits = tostring(math.floor(n))
	local out = ""
	for i = #digits, 1, -3 do
		local chunk = string.sub(digits, math.max(1, i - 2), i)
		out = if out == "" then chunk else chunk .. "," .. out
	end
	return out
end

-- Money as the HUD prints it: 12,500 then 123K, 1.2M, 12M.
function Kit.short(n: number): string
	local whole = math.floor(n)
	if whole < SHORT_FROM then
		return Kit.commas(whole)
	elseif whole < 1e6 then
		return `{math.floor(whole / 1e3)}K`
	end
	local millions = whole / 1e6
	if millions < 10 then
		return string.format("%.1fM", math.floor(millions * 10) / 10)
	end
	return `{Kit.commas(math.floor(millions))}M`
end

-- A distance in studs as the HUD prints it: "42 m", "1,240 m".
function Kit.metres(studs: number): string
	local metres = studs * METRES_PER_STUD
	local rounded = if metres < FINE_METRES then math.floor(metres + 0.5) else math.floor(metres / 10 + 0.5) * 10
	return `{Kit.commas(rounded)} m`
end

-- A number from server data, or nil when it isn't one.
function Kit.num(value: any): number?
	return if type(value) == "number" and value == value then value else nil
end

-- The atlas icon for a name the game uses ("Rifle", "pistols"), or nil.
function Kit.icon(name: string?): string?
	if name == nil then
		return nil
	end
	if Core.hasIcon(name) then
		return name
	end
	local lower = string.lower(name)
	if Core.hasIcon(lower) then
		return lower
	end
	return ICON_ALIASES[lower]
end

-- Makes `button` the on-screen button of an input action's binding (its
-- "Touch" one, or another the action lists), so pressing it is that input.
function Kit.bindButton(action: string, bindingName: string, button: GuiButton)
	task.spawn(function()
		local input = Movement.Inputs.waitFor(Players.LocalPlayer, action, INPUT_WAIT)
		local binding = input and input:FindFirstChild(bindingName)
		if binding == nil or not binding:IsA("InputBinding") then
			warn(`[Hud] the {action} input has no '{bindingName}' binding; its button can't press it`)
			return
		end
		binding.UIButton = button
	end)
end

-- The hover tag --------------------------------------------------------------

export type Tag = {
	show: (over: GuiObject, name: string, rarity: string?) -> (),
	refresh: (over: GuiObject, name: string, rarity: string?) -> (),
	hide: (over: GuiObject) -> (),
}

local function tagText(name: string, rarity: string?): string
	local words = Core.escape(name)
	local colour = if rarity then (Tokens.colour :: any)[rarity] else nil
	if rarity and typeof(colour) == "Color3" then
		words ..= `   <font color="#{colour:ToHex()}">{Core.escape(rarity)}</font>`
	end
	return words
end

-- One name tag for a group's buttons: shown above the one the mouse is over
-- (positioned by its centre, as Core.place leaves it).
function Kit.tag(group: Frame, z: number): Tag
	local plate = Core.plate(group, "NameTag", { radius = 8, glow = false, glass = 0.7, z = z })
	local root = plate.root
	root.AnchorPoint = Vector2.new(0.5, 1)
	root.AutomaticSize = Enum.AutomaticSize.X
	root.Size = UDim2.fromOffset(0, TAG_HEIGHT)
	root.Visible = false
	local label = Instance.new("TextLabel")
	label.Name = "Words"
	label.BackgroundTransparency = 1
	label.RichText = true
	label.FontFace = F.semibold
	label.TextSize = TAG_TEXT
	label.TextColor3 = C.text
	label.AutomaticSize = Enum.AutomaticSize.X
	label.Size = UDim2.fromScale(0, 1)
	label.ZIndex = z + 1
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, TAG_PAD)
	pad.PaddingRight = UDim.new(0, TAG_PAD)
	pad.Parent = label
	label.Parent = root

	local current: GuiObject? = nil
	local function show(over: GuiObject, name: string, rarity: string?)
		current = over
		label.Text = tagText(name, rarity)
		local centre = over.Position
		root.Position = UDim2.fromOffset(centre.X.Offset, centre.Y.Offset - over.Size.Y.Offset / 2 - TAG_GAP)
		root.Visible = true
	end
	return {
		show = show,
		refresh = function(over: GuiObject, name: string, rarity: string?)
			if current == over then
				show(over, name, rarity)
			end
		end,
		hide = function(over: GuiObject)
			if current == over then
				current = nil
				root.Visible = false
			end
		end,
	}
end

return Kit
