--!strict
--[[
	Quests (server)
	Every player's open-world quests: taken, checked live, handed in and paid.

	Architecture: NPCs and quests.
	Flow: KillTallies, Inventory, StoryFacts, levels -> Quests -> Experience,
	Wallet, Inventory, StoryFacts (rewards); Quests -> UiBridge (the HUD's
	TrackedQuest, the Journal tab)

	A quest is a checklist checked live (the user's design, 2026-12-06): the
	data is Tables.Quests, the rules Shared.Quests.Model and .Conditions, and
	the save (section "quests") holds only what is taken, the kill tally when
	it was taken, what is done and what is tracked.

	  taking      Quests.take(player, id): the talk screen will call it; quests
	              marked autoStart take themselves (on join, on levelling up,
	              after each quest)
	  progress    nothing to do: the checklist reads the bag, the kill tallies,
	              story facts, level and stable whenever asked; the HUD and the
	              Journal are refreshed when any of those change
	  handing in  Quests.talked(player, npc), which the townsfolk's talk prompts
	              will call; a quest with no hand-in completes the moment its
	              checklist holds

	Handing in re-checks the checklist and that every reward item will fit
	(bag or overflow), takes the items, records the quest done and pays (XP,
	dollars, items, story facts) in one step that can't yield, so rewards are
	paid once: rejoining, two requests at once or two players finishing
	together can't pay twice. Changes to what the checklist reads (the bag,
	kill tallies, story facts, the stable, the level) schedule one re-check
	per player for later in the frame, never in the middle of a hand-in.
	Nothing is taken until the player's kill tallies and story facts have
	loaded, so a kill baseline is never noted from an empty tally.

	For other services (nil/false with "not loaded" until the save is in):
	  Quests.take(player, id)      -> ok, error?
	  Quests.abandon(player, id)   -> ok, error?   story quests can't be dropped
	  Quests.talked(player, npc)   -> offers { { quest, locked, reasons } }; hands
	                                  in whatever that townsperson takes
	  Quests.status(player, id)    -> "available", "taken", "ready", "locked", ...
	  Quests.isDone(player, id)    -> boolean

	Intents (Shared/Screens/Satchel): Journal.Open, Journal.Track { quest },
	Journal.Untrack { quest }.

	To build:
	  [ ] Talk prompts on the townsfolk that call Quests.talked and show offers (dialogue task)
	  [ ] Missions: the Missions place sets a story fact when one is finished
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Conditions = require(ReplicatedStorage.Shared.Quests.Conditions)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
local Model = require(ReplicatedStorage.Shared.Quests.Model)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)

local Quests = {}

Quests.Needs = { "Saves", "UiBridge", "Inventory", "Wallet", "Experience", "Stables", "KillTallies", "StoryFacts" }

local SECTION = "quests"

local services -- every other service, by name (set in init)
local books: { [Player]: Model.Data } = {} -- the save's own table, edited in place
local pushing: { [Player]: boolean } = {}
local settling: { [Player]: boolean } = {}

-- The checklist reads kill tallies and story facts: nothing is taken or
-- noted until both have loaded for this player.
local function ready(player: Player): boolean
	return books[player] ~= nil and services.KillTallies.count(player, "") ~= nil and services.StoryFacts.has(player, "") ~= nil
end

local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

-- What the checklist reads, gathered for one check: the bag is counted once.
local function factsFor(player: Player, book: Model.Data): Conditions.Facts
	local bag: { [string]: number }? = nil
	return {
		level = levelOf(player),
		bagCount = function(key)
			if bag == nil then
				local counts = {}
				for _, record in services.Inventory.bag(player) do
					counts[record.key] = (counts[record.key] or 0) + record.count
				end
				bag = counts
			end
			return (bag :: { [string]: number })[key] or 0
		end,
		doneCount = function(id)
			local done = book.done[id]
			return if done then done.n else 0
		end,
		fact = function(name)
			return services.StoryFacts.has(player, name) == true
		end,
		tally = function(npcType)
			return services.KillTallies.count(player, npcType) or 0
		end,
		stable = function()
			return #services.Stables.list(player)
		end,
	}
end

local function nameOf(kind: string, key: string): string
	if kind == "item" then
		local def = Items[key]
		return if def then def.name else key
	elseif kind == "creature" then
		local row = NpcTypes[key]
		return if type(row) == "table" and row.name then row.name else key
	elseif kind == "quest" then
		local quest = Model.get(key)
		return if quest then quest.name else key
	end
	return key
end

local function rewardTextFor(player: Player): (Model.Rewards) -> string
	local level = levelOf(player)
	return function(rewards)
		return Model.rewardText(rewards, function(source)
			return Levels.forSource(level, source)
		end, nameOf)
	end
end

-- One HUD and Journal update per player per resumption cycle.
local function pushSoon(player: Player)
	if pushing[player] then
		return
	end
	pushing[player] = true
	task.defer(function()
		pushing[player] = nil
		local book = books[player]
		if book and player.Parent then
			local facts = factsFor(player, book)
			services.UiBridge.set(player, "TrackedQuest", Model.tracker(book, facts, nameOf))
			services.UiBridge.set(player, "Journal", Model.journal(book, facts, nameOf, rewardTextFor(player), os.time()))
		end
	end)
end

local function changed(player: Player)
	services.Saves.dirty(player)
	pushSoon(player)
end

-- Handing in ----------------------------------------------------------------------------

local function pay(player: Player, id: string, rewards: Model.Rewards)
	local why = `quest:{id}`
	if rewards.xp then
		local xp, err = services.Experience.award(player, rewards.xp)
		if xp == nil then
			warn(`[Quests] {player.Name} got no XP for {id}: {err}`)
		end
	end
	if rewards.dollars then
		local ok, err = services.Wallet.pay(player, rewards.dollars, why)
		if not ok then
			warn(`[Quests] {player.Name} got no dollars for {id}: {err}`)
		end
	end
	for _, item in rewards.items or {} do
		local result, err = services.Inventory.grant(player, item.key, item.count, why)
		if result == nil then
			warn(`[Quests] {player.Name} got no {item.key} for {id}: {err}`)
		end
	end
	for _, fact in rewards.facts or {} do
		services.StoryFacts.set(player, fact)
	end
end

local startAuto -- below: finishing a quest can unlock the next

-- Puts back items a hand-in took, saying so if any can't go back.
local function giveBack(player: Player, id: string, taken: { { key: string, count: number } })
	for _, back in taken do
		local result, err = services.Inventory.grant(player, back.key, back.count, `unquest:{id}`)
		if result == nil then
			warn(`[Quests] LOST {back.count} {back.key} of {player.UserId} giving back a failed hand-in of {id} ({err})`)
		end
	end
end

-- Re-checks, takes the items, records it done and pays, in one step that
-- can't yield. Returns whether it was handed in; a quest whose reward items
-- won't fit waits, ready, until they do.
local function handIn(player: Player, book: Model.Data, id: string): boolean
	local plan = Model.plan(book, id, factsFor(player, book))
	if plan == nil then
		return false
	end
	for _, item in plan.rewards.items or {} do
		if not services.Inventory.canGrant(player, item.key, item.count, `quest:{id}`) then
			return false
		end
	end
	local taken = {}
	for _, take in plan.takes do
		local ok, err = services.Inventory.take(player, take.key, take.count, `quest:{id}`)
		if not ok then
			-- Counted just above without a yield, so this is a broken invariant.
			giveBack(player, id, taken)
			warn(`[Quests] {player.Name} couldn't hand in {id}: taking {take.count} {take.key} failed ({err})`)
			return false
		end
		table.insert(taken, take)
	end
	local rewards = Model.finish(book, id, os.time())
	if rewards == nil then
		giveBack(player, id, taken)
		warn(`[Quests] {player.Name}'s {id} was no longer taken at hand-in; items given back`)
		return false
	end
	pay(player, id, rewards)
	local quest = Model.get(id)
	services.UiBridge.moment(player, "QUEST COMPLETE", if quest then quest.name else id)
	changed(player)
	startAuto(player, book)
	return true
end

-- Quests with no hand-in complete the moment their checklist holds.
local function settle(player: Player)
	local book = books[player]
	if book == nil or not ready(player) then
		return
	end
	local facts = factsFor(player, book)
	if Model.fillBaselines(book, facts) then
		services.Saves.dirty(player)
	end
	for _, id in Model.autoCompletes(book, facts) do
		handIn(player, book, id)
	end
	pushSoon(player)
end

-- One re-check per player per resumption cycle, after whatever changed has finished.
local function settleSoon(player: Player)
	if settling[player] then
		return
	end
	settling[player] = true
	task.defer(function()
		settling[player] = nil
		settle(player)
	end)
end

function startAuto(player: Player, book: Model.Data)
	if not ready(player) then
		return
	end
	for _, id in Model.autoStarts(book, factsFor(player, book), os.time()) do
		if Model.take(book, id, factsFor(player, book), os.time()) then
			changed(player)
		end
	end
end

local function onLoaded(player: Player, save: any)
	local book, fixes = Model.repair(save[SECTION])
	save[SECTION] = book
	if #fixes > 0 then
		warn(`[Quests] repaired {player.UserId}'s quests: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	books[player] = book
	-- After every other section's loader has run: the checklist reads them.
	task.defer(function()
		if books[player] == book then
			startAuto(player, book)
			settle(player)
		end
	end)
	player:GetAttributeChangedSignal("Level"):Connect(function()
		local current = books[player]
		if current then
			startAuto(player, current)
			settleSoon(player)
		end
	end)
end

-- API ------------------------------------------------------------------------------------

function Quests.take(player: Player, id: string): (boolean, string?)
	local book = books[player]
	if book == nil or not ready(player) then
		return false, "not loaded"
	end
	local ok, err = Model.take(book, id, factsFor(player, book), os.time())
	if ok then
		changed(player)
		settleSoon(player) -- what it asks may already hold
	end
	return ok, err
end

function Quests.abandon(player: Player, id: string): (boolean, string?)
	local book = books[player]
	if book == nil then
		return false, "not loaded"
	end
	local ok, err = Model.abandon(book, id)
	if ok then
		changed(player)
	end
	return ok, err
end

function Quests.talked(player: Player, npc: string): { Model.Offer }
	local book = books[player]
	if book == nil or not ready(player) then
		return {}
	end
	for _, id in Model.turnIns(book, npc, factsFor(player, book)) do
		handIn(player, book, id)
	end
	return Model.offers(book, npc, factsFor(player, book), os.time())
end

function Quests.status(player: Player, id: string): string
	local book = books[player]
	if book == nil then
		return "not loaded"
	end
	return Model.status(book, id, factsFor(player, book), os.time())
end

function Quests.isDone(player: Player, id: string): boolean
	local book = books[player]
	return book ~= nil and book.done[id] ~= nil
end

-- Lifecycle ------------------------------------------------------------------------------

function Quests.init(registry)
	services = registry
	services.Saves.section(SECTION, Model.new)
end

function Quests.start()
	services.Saves.onLoaded(onLoaded)
	services.KillTallies.onChanged(settleSoon)
	services.StoryFacts.onChanged(settleSoon)
	services.Inventory.onChanged(settleSoon)
	services.Stables.onChanged(settleSoon)

	local UiBridge = services.UiBridge
	UiBridge.on("Journal.Open", function(player)
		if books[player] == nil then
			return false, "not loaded"
		end
		pushSoon(player)
		return true
	end)
	UiBridge.on("Journal.Track", function(player, payload)
		local book = books[player]
		if book == nil then
			return false, "not loaded"
		end
		local ok, err = Model.track(book, payload.quest)
		if ok then
			changed(player)
		end
		return ok, err
	end)
	UiBridge.on("Journal.Untrack", function(player, payload)
		local book = books[player]
		if book == nil then
			return false, "not loaded"
		end
		local ok, err = Model.untrack(book, payload.quest)
		if ok then
			changed(player)
		end
		return ok, err
	end)

	Players.PlayerRemoving:Connect(function(player)
		books[player] = nil
		pushing[player] = nil
		settling[player] = nil
	end)
end

return Quests
