--!strict
--[[
	Dialogue: the rules of a talk with a townsperson, as plain functions over
	Tables.Dialogues. No Instances and no network: the server's Npc/Dialogue
	and the client's DialogueController share them, and so do the tests.

	  Dialogue.get(npc) -> Talk?           the talk of a looks key
	  Dialogue.opening(talk, statusOf, turnedDown) -> node id
	      statusOf(quest) gives Quests' status ("available", "taken",
	      "ready", "done", ...); turnedDown(quest) whether the player said no
	      to its offer since joining
	  Dialogue.mark(talk, statusOf) -> "offer" | "ready" | nil   the marker
	      over the townsperson: a quest to offer, or one to hand in here
	  Dialogue.offers(talk, quest), Dialogue.handsIn(talk, quest)   whether one
	      of its nodes offers or hands in that quest (the server's check on
	      the client's ACCEPT and hand-in)
	  Dialogue.quests(talk) -> { quest }   every quest its offer and hand-in
	      nodes name (the talk's quest cards)
	  Dialogue.check(talks, quests, looks) -> { problem }   the data's rules
	Typing (child): when each letter of a line shows.
]]

local QuestTable = require(script.Parent.Tables.Quests)
local Talks = require(script.Parent.Tables.Dialogues)

export type Talk = Talks.Talk
export type Node = Talks.Node
export type Answer = Talks.Answer
export type Mark = "offer" | "ready"

local Dialogue = {}

Dialogue.PROMPT = "TalkPrompt" -- the Talk prompt's name on a townsperson (server builds, device draws)
-- Where over a townsperson's root the prompt and the ! or ? marker sit: the top of the R6 head (Avatar/NpcBody).
Dialogue.PROMPT_AT = Vector3.new(0, 2, 0)
-- Dialogue.HandIn's answer when the reward won't fit: the talk goes on to the node's `full` line.
Dialogue.NO_ROOM = "no room"

Dialogue.MIN_ANSWERS = 2
Dialogue.MAX_ANSWERS = 4 -- the answer stack's room (the approved design)
Dialogue.MAX_SAY = 160 -- letters that fit the bubble on a phone, at its text size
Dialogue.MAX_ANSWER = 40 -- letters that fit one answer button on a phone

-- Quests' statuses that mean the quest can be taken now ("full": the log is,
-- so taking it says why; the offer still shows).
local OFFERABLE = { available = true, full = true }
local FINISHED = { done = true, cooldown = true, maxed = true }
local KINDS = { line = true, choice = true, offer = true, turnIn = true }
local ENTRIES = { "offer", "back", "taken", "ready", "done" }

function Dialogue.get(npc: string): Talk?
	return Talks[npc]
end

function Dialogue.opening(talk: Talk, statusOf: (string) -> string, turnedDown: (string) -> boolean): string
	local finished: string? = nil
	for _, arc in talk.opens do
		local status = statusOf(arc.quest)
		if status == "ready" and arc.ready then
			return arc.ready
		elseif (status == "taken" or status == "ready") and arc.taken then
			return arc.taken
		elseif OFFERABLE[status] and arc.offer then
			return if arc.back and turnedDown(arc.quest) then arc.back else arc.offer
		elseif FINISHED[status] and arc.done then
			finished = arc.done
		end
	end
	return finished or talk.idle
end

function Dialogue.mark(talk: Talk, statusOf: (string) -> string): Mark?
	local mark: Mark? = nil
	for _, arc in talk.opens do
		local status = statusOf(arc.quest)
		if status == "ready" and arc.ready then
			return "ready" -- a hand-in beats an offer: it pays now
		elseif OFFERABLE[status] and arc.offer then
			mark = "offer"
		end
	end
	return mark
end

local function hasNode(talk: Talk, kind: string, quest: string): boolean
	for _, node in talk.nodes do
		if node.kind == kind and node.quest == quest then
			return true
		end
	end
	return false
end

function Dialogue.offers(talk: Talk, quest: string): boolean
	return hasNode(talk, "offer", quest)
end

function Dialogue.handsIn(talk: Talk, quest: string): boolean
	return hasNode(talk, "turnIn", quest)
end

function Dialogue.quests(talk: Talk): { string }
	local out = {}
	for _, node in talk.nodes do
		if node.quest and not table.find(out, node.quest) then
			table.insert(out, node.quest)
		end
	end
	table.sort(out)
	return out
end

-- The checks --------------------------------------------------------------------

local function hasDash(text: string): boolean
	return string.find(text, "--", 1, true) ~= nil or string.find(text, "\u{2014}", 1, true) ~= nil
		or string.find(text, "\u{2013}", 1, true) ~= nil
end

-- Where a node can go next.
local function nextOf(node: Node): { string }
	local out = {}
	if node.go then
		table.insert(out, node.go)
	end
	for _, a in node.answers or {} do
		table.insert(out, a.go)
	end
	for _, id in { node.accept, node.reject, node.full } do
		if id then
			table.insert(out, id)
		end
	end
	return out
end

local function checkTalk(npc: string, talk: Talk, quests: { [string]: QuestTable.Quest }, bad: (string) -> ())
	local function text(where: string, value: any, max: number)
		if type(value) ~= "string" or value == "" then
			bad(`{npc}.{where}: needs text`)
		elseif hasDash(value) then
			bad(`{npc}.{where}: no dashes in UI text ({value})`)
		elseif utf8.len(value) and (utf8.len(value) :: number) > max then
			bad(`{npc}.{where}: over {max} letters`)
		end
	end
	local function node(where: string, id: string?)
		if id ~= nil and talk.nodes[id] == nil then
			bad(`{npc}.{where}: no node '{id}'`)
		end
	end
	local function questOf(where: string, id: string?, role: "giver" | "turnIn")
		local quest = id and quests[id]
		if quest == nil then
			bad(`{npc}.{where}: no quest '{tostring(id)}'`)
			return
		end
		local who = if role == "giver" then quest.giver else quest.turnIn
		if who ~= npc then
			bad(`{npc}.{where}: {id}'s {role} isn't {npc}`)
		end
	end

	text("speaker", talk.speaker, Dialogue.MAX_ANSWER)
	text("role", talk.role, Dialogue.MAX_ANSWER)
	if talk.nodes[talk.idle] == nil then
		bad(`{npc}.idle: no node '{tostring(talk.idle)}'`)
	end
	for i, arc in talk.opens do
		if quests[arc.quest] == nil then
			bad(`{npc}.opens[{i}]: no quest '{tostring(arc.quest)}'`)
		end
		local any = false
		for _, entry in ENTRIES do
			local id = (arc :: any)[entry]
			if id then
				any = true
				node(`opens[{i}].{entry}`, id)
			end
		end
		if not any then
			bad(`{npc}.opens[{i}]: opens nowhere`)
		end
		if arc.offer and not Dialogue.offers(talk, arc.quest) then
			bad(`{npc}.opens[{i}]: offers {arc.quest} but no offer node shows it`)
		end
		if arc.ready and not Dialogue.handsIn(talk, arc.quest) then
			bad(`{npc}.opens[{i}]: takes {arc.quest} in but no turnIn node does`)
		end
	end

	for id, n in talk.nodes do
		if not KINDS[n.kind] then
			bad(`{npc}.{id}: unknown kind '{tostring(n.kind)}'`)
			continue
		end
		text(`{id}.say`, n.say, Dialogue.MAX_SAY)
		node(`{id}.go`, n.go)
		if n.kind == "choice" then
			local answers = n.answers or {}
			if #answers < Dialogue.MIN_ANSWERS or #answers > Dialogue.MAX_ANSWERS then
				bad(`{npc}.{id}: {Dialogue.MIN_ANSWERS} to {Dialogue.MAX_ANSWERS} answers, not {#answers}`)
			end
			for i, a in answers do
				text(`{id}.answers[{i}]`, a.text, Dialogue.MAX_ANSWER)
				node(`{id}.answers[{i}]`, a.go)
			end
		elseif n.kind == "offer" then
			questOf(id, n.quest, "giver")
			if n.accept == nil or n.reject == nil then
				bad(`{npc}.{id}: an offer needs accept and reject`)
			end
			node(`{id}.accept`, n.accept)
			node(`{id}.reject`, n.reject)
		elseif n.kind == "turnIn" then
			questOf(id, n.quest, "turnIn")
			if n.full == nil then
				bad(`{npc}.{id}: a hand-in needs a node for when the reward won't fit`)
			end
			node(`{id}.full`, n.full)
		end
		if n.kind ~= "line" and n.kind ~= "turnIn" and n.go ~= nil then
			bad(`{npc}.{id}: a {n.kind} goes on through its buttons, not go`)
		end
	end

	-- Every node can be reached, and NEXT alone never goes round in a circle.
	local reached: { [string]: boolean } = {}
	local queue = { talk.idle }
	for _, arc in talk.opens do
		for _, entry in ENTRIES do
			local id = (arc :: any)[entry]
			if id then
				table.insert(queue, id)
			end
		end
	end
	while #queue > 0 do
		local id = table.remove(queue) :: string
		local n = talk.nodes[id]
		if reached[id] or n == nil then
			continue
		end
		reached[id] = true
		for _, nextId in nextOf(n) do
			table.insert(queue, nextId)
		end
	end
	for id in talk.nodes do
		if not reached[id] then
			bad(`{npc}.{id}: nothing leads here`)
		end
	end
	for id, n in talk.nodes do
		local seen: { [string]: boolean } = {}
		local at: Node? = n
		local atId = id
		while at and at.kind == "line" and at.go do
			if seen[atId] then
				bad(`{npc}.{id}: NEXT goes round in a circle`)
				break
			end
			seen[atId] = true
			atId = at.go
			at = talk.nodes[atId]
		end
	end
end

function Dialogue.check(
	talks: { [string]: Talk },
	quests: { [string]: QuestTable.Quest },
	looks: { [string]: any }
): { string }
	local problems = {}
	local function bad(problem: string)
		table.insert(problems, problem)
	end
	for npc, talk in talks do
		if looks[npc] == nil then
			bad(`{npc}: no townsperson with that looks key (Tables.Townsfolk)`)
		end
		checkTalk(npc, talk, quests, bad)
	end
	table.sort(problems)
	return problems
end

return Dialogue
