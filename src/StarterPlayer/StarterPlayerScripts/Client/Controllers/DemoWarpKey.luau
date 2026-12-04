--[[
	DemoWarpKey: B jumps to the next monster or boss to try out. User,
	2026-12-03: "lets also make a space for demoing mobs and boss fights.
	maybe assign it a letter in the keyboard. that teleports us to an arena".

	Each press of B moves you to the next spot in Shared.Tables.DemoStations
	(Old Rattlebarrel, the Judge, the tarantula nest, the scorpion den, the
	snake pit, the coyote and wolf dens, the gunslinger yard, then back to the
	spawn); Shift+B goes back one. A title card names the spot. Studio or the
	game's owner only; the server (Services/World/DemoArena) checks the same
	and does the move.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DemoStations = require(ReplicatedStorage.Shared.Tables.DemoStations)
local Net = require(ReplicatedStorage.Shared.Net)
local Ui = require(script.Parent.Parent.Ui)

local DemoWarpKey = {}
DemoWarpKey.Needs = {}

local KEY = Enum.KeyCode.B
local CARD_SECONDS = 1.8

local localPlayer = Players.LocalPlayer
local index = 0 -- the station last asked for; 0 before the first press
local screen: ScreenGui? = nil
local card: { root: GuiObject, play: (number) -> () }? = nil

local function allowed(): boolean
	return RunService:IsStudio() or localPlayer.UserId == game.CreatorId
end

local function show(station: DemoStations.Station, i: number)
	if screen == nil then
		local gui = Instance.new("ScreenGui")
		gui.Name = "DemoWarp"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 30
		gui.Parent = localPlayer:WaitForChild("PlayerGui")
		screen = gui
	end
	if card then
		card.root:Destroy()
	end
	card = Ui.Surfaces.titleCard(screen :: ScreenGui, {
		text = station.name,
		sub = `demo {i}/{#DemoStations}  ·  {station.sub}`,
	})
	;(card :: any).play(CARD_SECONDS)
end

local function go(step: number)
	local n = #DemoStations
	index = ((index - 1 + step) % n) + 1
	show(DemoStations[index], index)
	Net.send("DemoWarp", index)
end

function DemoWarpKey.init(_registry) end

function DemoWarpKey.start()
	if not allowed() then
		return
	end
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.KeyCode ~= KEY then
			return
		end
		local back = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		if back and index == 0 then
			index = 1 -- Shift+B first: the last station
		end
		go(if back then -1 else 1)
	end)
end

return DemoWarpKey
