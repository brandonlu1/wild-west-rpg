--!strict
--[[
	TesterCommands: chat commands for testers only (Shared/Util/Tester:
	anyone in Studio, the game's owner in a live server). A command's message
	is sunk, so nobody else sees it; anyone else typing one gets nothing.

	  /max  the user's "make me lvl 100 with all the skill trees maxed"
	        (2026-12-13): level 30 plus 70 Renown, every profession at its
	        cap, every rank of every skill tree (SkillRules tester points
	        cover what the levels don't earn) and the working augments in
	        slots 1 to 3. Saved like any progress; a respec still refunds a
	        tree. The level-ups pay what level-ups pay (20 Eagles a level), once.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local ExperienceTable = require(ReplicatedStorage.Shared.Tables.Experience)
local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)
local Tester = require(ReplicatedStorage.Shared.Util.Tester)

local TesterCommands = {}
TesterCommands.Needs = { "Experience", "Professions", "Skills", "UiBridge" }

-- The user's "lvl 100": the level cap, then Renown levels for the rest.
local TOTAL_LEVELS = 100
-- The only augments with working effects so far (Tables/SkillTrees).
local SLOTTED_AUGMENTS = { "SteadyAim", "DoubleJump", "DoubleRoll", "Roll" }

local services

local function maxOut(player: Player)
	local cap = ExperienceTable.CAP
	local renown = TOTAL_LEVELS - cap
	local ok, problem = services.Experience.set(player, cap, renown)
	if not ok then
		services.UiBridge.toast(player, `/max: {problem}`, "bad")
		return
	end
	for _, id in ProfessionsTable.LIST do
		services.Professions.setLevel(player, id, ProfessionsTable.CAP)
	end
	local fellShort = services.Skills.maxOut(player) or {}
	if #fellShort > 0 then
		warn(`[TesterCommands] /max left {#fellShort} skills short: {table.concat(fellShort, "; ")}`)
	end
	for slot, id in SLOTTED_AUGMENTS do
		local slotted, why = services.Skills.assign(player, id, slot)
		if not slotted then
			warn(`[TesterCommands] /max couldn't slot {id} in slot {slot}: {why}`)
		end
	end
	services.UiBridge.moment(player, {
		look = "banner",
		kicker = "Test tools",
		title = "Maxed out",
		sub = `Level {cap} · Renown {renown} · every skill tree full`,
	})
end

local function addCommand(alias: string, run: (Player) -> ())
	local command = Instance.new("TextChatCommand")
	command.Name = "Tester" .. string.sub(alias, 2)
	command.PrimaryAlias = alias
	command.AutocompleteVisible = false
	command.Triggered:Connect(function(source: TextSource)
		local player = Players:GetPlayerByUserId(source.UserId)
		if player and Tester.is(player) then
			run(player)
		end
	end)
	command.Parent = TextChatService
end

function TesterCommands.init(registry)
	services = registry
end

function TesterCommands.start()
	addCommand("/max", maxOut)
end

return TesterCommands
