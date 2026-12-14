--!strict
--[[
	Dialogue (server)
	The townsfolk's talks (lines in Shared.Tables.Dialogues, rules in
	Shared.Dialogue; the approved talk screen, user 2026-12-14). Every
	townsperson with a talk, outside the gallery, gets a Talk prompt (E,
	drawn by the device's DialogueController). Pressing it opens the Dialogue
	screen at the node the player's quests choose and holds them still
	(Movement.Talk). The device walks the lines; the server does the quest
	actions, each checked against the open talk and its reach:
	  Dialogue.Accept { quest }   takes a quest this talk offers
	  Dialogue.Reject { quest }   remembered until they leave the server, so
	                              the next talk opens on the offer's "back"
	  Dialogue.HandIn { quest }   hands in a quest this talk takes in; error
	                              Rules.NO_ROOM when the reward won't fit, so
	                              the device goes on to the node's `full` line
	  Dialogue.Leave              the talk is over
	A talk also ends on a step out of reach, a hit, a new character or leaving.

	The marker over a townsperson (! to offer, ? to hand in) is per player:
	the TalkMarks hud bit, sent after their quests change, only if it did.

	Architecture: NPCs and quests.
	Flow: prompt -> Dialogue -> Quests -> UiBridge.open / set
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local PromptKeys = require(ReplicatedStorage.Shared.Tables.PromptKeys)
local Rules = require(ReplicatedStorage.Shared.Dialogue)
local Talks = require(ReplicatedStorage.Shared.Tables.Dialogues)
local TownNpc = require(ReplicatedStorage.Shared.Avatar.TownNpc)

local Dialogue = {}

Dialogue.Needs = { "UiBridge", "Quests" }

local SCREEN = "Dialogue"
local MARKS = "TalkMarks"
local GALLERY = "gallery" -- the demo station's rows of every townsperson: not for talking
local PROMPT_REACH = 10 -- studs
local TALK_REACH = 16 -- studs; past the prompt's, so a knock back doesn't end a talk
local REACH_CHECK = 0.5 -- seconds between checks that each talker is still in reach
local TAKE_ERRORS: { [string]: string } = {
	full = "Your quest log is full. Drop a quest first.",
	taken = "You're already on that one.",
	ready = "You're already on that one.",
	["not loaded"] = "Still loading your save.",
}

type Npc = { model: Model, key: string, talk: Rules.Talk, root: BasePart, prompt: ProximityPrompt }
type Session = { npc: Npc, character: Model, health: number, hurt: RBXScriptConnection? }

local services
local npcs: { [ProximityPrompt]: Npc } = {}
local byModel: { [Model]: Npc } = {}
local sessions: { [Player]: Session } = {}
local turnedDown: { [Player]: { [string]: true } } = {}
local sentMarks: { [Player]: string } = {}
local talkCount = 0

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function inReach(player: Player, npc: Npc): boolean
	local root = rootOf(player)
	return root ~= nil and npc.model.Parent ~= nil and (root.Position - npc.root.Position).Magnitude <= TALK_REACH
end

local function endTalk(player: Player, tellClient: boolean)
	local session = sessions[player]
	if session == nil then
		return
	end
	sessions[player] = nil
	if session.hurt then
		session.hurt:Disconnect()
	end
	Movement.Talk.set(session.character, false)
	if tellClient then
		services.UiBridge.close(player, SCREEN)
	end
end

local function loaded(player: Player, talk: Rules.Talk): boolean
	for _, arc in talk.opens do
		if services.Quests.status(player, arc.quest) == "not loaded" then
			return false
		end
	end
	return true
end

local function open(player: Player, npc: Npc)
	if sessions[player] or not inReach(player, npc) then
		return
	end
	local character = player.Character :: Model
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return
	end
	local seat = humanoid.SeatPart
	if seat then
		local words = if Movement.Ride.find(seat) then "Climb off your horse to talk." else "Stand up to talk."
		services.UiBridge.toast(player, words, "bad")
		return
	end
	local talk = npc.talk
	if not loaded(player, talk) then
		services.UiBridge.toast(player, "Still loading your save.", "bad")
		return
	end
	local function statusOf(quest: string): string
		return services.Quests.status(player, quest)
	end
	local saidNo = turnedDown[player]
	local start = Rules.opening(talk, statusOf, function(quest)
		return saidNo ~= nil and saidNo[quest] == true
	end)
	local cards = {}
	for _, quest in Rules.quests(talk) do
		local card = services.Quests.card(player, quest)
		if card then
			table.insert(cards, card)
		end
	end
	local session: Session = { npc = npc, character = character, health = humanoid.Health }
	-- A hit ends the talk: nobody stands frozen in a fight.
	session.hurt = humanoid.HealthChanged:Connect(function(health)
		if health < session.health then
			endTalk(player, true)
		else
			session.health = health
		end
	end)
	sessions[player] = session
	Movement.Talk.set(character, true)
	talkCount += 1
	services.UiBridge.open(player, SCREEN, {
		talk = talkCount,
		npc = npc.key,
		start = start,
		cards = cards,
		at = npc.root.CFrame,
		model = npc.model,
		reach = TALK_REACH,
	})
end

-- Runs a quest action for a player still in the talk they opened, in reach.
local function inTalk(action: (Player, Session, string) -> (boolean, string?))
	return function(player: Player, payload: { [string]: any }): (boolean, string?)
		local session = sessions[player]
		if session == nil or not inReach(player, session.npc) then
			endTalk(player, true)
			return false, "That talk is over."
		end
		return action(player, session, payload.quest)
	end
end

local function accept(player: Player, session: Session, quest: string): (boolean, string?)
	if not Rules.offers(session.npc.talk, quest) then
		return false, "That isn't on offer here."
	end
	local ok, err = services.Quests.take(player, quest)
	if not ok then
		return false, TAKE_ERRORS[err or ""] or "You can't take that quest now."
	end
	local saidNo = turnedDown[player]
	if saidNo then
		saidNo[quest] = nil
	end
	return true, nil
end

local function reject(player: Player, session: Session, quest: string): (boolean, string?)
	if not Rules.offers(session.npc.talk, quest) then
		return false, "That isn't on offer here."
	end
	local saidNo = turnedDown[player] or {}
	saidNo[quest] = true
	turnedDown[player] = saidNo
	return true, nil
end

local function handIn(player: Player, session: Session, quest: string): (boolean, string?)
	if not Rules.handsIn(session.npc.talk, quest) then
		return false, "You can't hand that in here."
	end
	local ok, err = services.Quests.claim(player, quest, session.npc.key)
	if not ok and err == services.Quests.NO_ROOM then
		return false, Rules.NO_ROOM
	end
	return ok, err
end

-- The markers this player sees, sent only when they change.
local function pushMarks(player: Player)
	local function statusOf(quest: string): string
		return services.Quests.status(player, quest)
	end
	local marks = {}
	for key, talk in Talks do
		local mark = Rules.mark(talk, statusOf)
		if mark then
			table.insert(marks, { npc = key, mark = mark })
		end
	end
	table.sort(marks, function(a, b)
		return a.npc < b.npc
	end)
	local words = {}
	for _, entry in marks do
		table.insert(words, `{entry.npc}={entry.mark}`)
	end
	local sent = table.concat(words, ",")
	if sentMarks[player] ~= sent then
		sentMarks[player] = sent
		services.UiBridge.set(player, MARKS, { marks = marks })
	end
end

local function addNpc(instance: Instance)
	if not instance:IsA("Model") or byModel[instance] or instance:GetAttribute("Where") == GALLERY then
		return
	end
	local key = instance:GetAttribute("Npc")
	local talk = if typeof(key) == "string" then Rules.get(key) else nil
	local root = instance.PrimaryPart
	if talk == nil or root == nil then
		return
	end
	local spot = Instance.new("Attachment")
	spot.Name = Rules.PROMPT
	spot.Position = Rules.PROMPT_AT
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = Rules.PROMPT
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.ActionText = "Talk"
	prompt.ObjectText = talk.speaker
	PromptKeys.apply(prompt)
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = PROMPT_REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = spot
	spot.Parent = root
	local npc: Npc = { model = instance, key = key :: string, talk = talk, root = root, prompt = prompt }
	npcs[prompt] = npc
	byModel[instance] = npc
end

local function removeNpc(instance: Instance)
	local npc = if instance:IsA("Model") then byModel[instance] else nil
	if npc == nil then
		return
	end
	byModel[npc.model] = nil
	npcs[npc.prompt] = nil
	for player, session in sessions do
		if session.npc == npc then
			endTalk(player, true)
		end
	end
end

function Dialogue.init(registry)
	services = registry
end

function Dialogue.start()
	local UiBridge = services.UiBridge
	UiBridge.on("Dialogue.Accept", inTalk(accept))
	UiBridge.on("Dialogue.Reject", inTalk(reject))
	UiBridge.on("Dialogue.HandIn", inTalk(handIn))
	UiBridge.on("Dialogue.Leave", function(player)
		endTalk(player, false)
		return true
	end)
	services.Quests.onChanged(pushMarks)
	ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
		local npc = npcs[prompt]
		if npc then
			open(player, npc)
		end
	end)
	CollectionService:GetInstanceAddedSignal(TownNpc.TAG):Connect(addNpc)
	CollectionService:GetInstanceRemovedSignal(TownNpc.TAG):Connect(removeNpc)
	for _, instance in CollectionService:GetTagged(TownNpc.TAG) do
		addNpc(instance)
	end
	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			endTalk(player, true)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		endTalk(player, false)
		turnedDown[player] = nil
		sentMarks[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(REACH_CHECK)
			for player, session in sessions do
				if not inReach(player, session.npc) then
					endTalk(player, true)
				end
			end
		end
	end)
end

return Dialogue
