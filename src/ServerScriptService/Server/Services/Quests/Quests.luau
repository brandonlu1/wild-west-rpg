--!strict
--[[
	Quests (server)
	Every player's open-world quests: taken, checked live, handed in and paid.

	Architecture: NPCs and quests.
	Flow: KillTallies, Inventory, StoryFacts, Stables, levels -> Quests ->
	Experience, Wallet, Inventory, StoryFacts (rewards); Quests -> UiBridge
	(the HUD's TrackedQuest, the Journal tab)

	A quest is a checklist checked live (the user's design, 2026-12-06): the
	data is Tables.Quests, the rules Shared.Quests.Model and .Conditions, and
	the save (section "quests") holds only what is taken, the kill tally when
	it was taken, what is done and what is tracked.

	One re-check per player per frame does everything: quests marked
	autoStart take themselves, kill baselines are filled in, and quests with
	no hand-in complete the moment their checklist holds. It runs after
	anything the checklist reads changes (the bag, a kill of a creature some
	quest counts, a story fact, the stable, the level), never in the middle of
	a hand-in. The HUD's tracked quest and the Journal are sent only when what
	they show has changed (or the Journal is opened).

	Handing in re-checks the checklist and that every reward item will fit
	once the handed-over items are gone (bag or overflow), takes the items, records the quest done and pays (XP,
	dollars, items, story facts) in one step that can't yield, so rewards are
	paid once: rejoining, two requests at once or two players finishing
	together can't pay twice. A quest can't be taken while the player's kill
	tallies haven't loaded (Model.take), so a baseline never starts from zero.

	For other services (the dialogue system will call these; nil/false with
	"not loaded" until the save is in):
	  Quests.take(player, id)        -> ok, error?
	  Quests.abandon(player, id)     -> ok, error?   story quests can't be dropped
	  Quests.turnIn(player, npc)     -> ids handed in to that townsperson
	  Quests.offers(player, npc)     -> { { quest, locked, reasons } } what they offer now
	  Quests.onCompleted(fn(player, id))  every finished quest, after its rewards

	Intents (Shared/Screens/Satchel): Journal.Open, Journal.Track { quest },
	Journal.Untrack { quest }.

	To build:
	  [ ] Talk prompts on the townsfolk that use turnIn and offers (dialogue task)
	  [ ] Missions: the Missions place sets a story fact when one is finished
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Conditions = require(ReplicatedStorage.Shared.Quests.Conditions)
local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
local Model = require(ReplicatedStorage.Shared.Quests.Model)

local Quests = {}

Quests.Needs = { "Saves", "UiBridge", "Inventory", "Wallet", "Experience", "Stables", "KillTallies", "StoryFacts" }

local SECTION = "quests"

local services -- every other service, by name (set in init)
local completedListeners: { (Player, string) -> () } = {}
local books: { [Player]: Model.Data } = {} -- the save's own table, edited in place
local lastTracker: { [Player]: string } = {}
local lastJournal: { [Player]: string } = {}

local function levelOf(player: Player): number
	return services.Experience.level(player) or 1
end

-- What the checklist reads, for one player.
local function contextFor(player: Player, book: Model.Data): Conditions.Context
	return {
		level = levelOf(player),
		bagCount = function(key)
			return services.Inventory.bagCount(player, key)
		end,
		doneCount = function(id)
			local done = book.done[id]
			return if done then done.n else 0
		end,
		fact = function(name)
			return services.StoryFacts.has(player, name) == true
		end,
		tally = function(npcType)
			return services.KillTallies.count(player, npcType)
		end,
		horses = function()
			return services.Stables.count(player)
		end,
	}
end

-- Runs fn(player) at most once per player per resumption cycle, after
-- whatever asked for it has finished.
local function oncePerFrame(fn: (Player) -> ()): (Player) -> ()
	local queued: { [Player]: boolean } = {}
	return function(player)
		if queued[player] then
			return
		end
		queued[player] = true
		task.defer(function()
			queued[player] = nil
			if player.Parent then
				fn(player)
			end
		end)
	end
end

-- Sends the tracked quest and the Journal, each only if it changed.
local pushSoon = oncePerFrame(function(player)
	local book = books[player]
	if book == nil then
		return
	end
	local ctx = contextFor(player, book)
	local tracker = Model.tracker(book, ctx)
	local trackerKey = `{tracker.title or ""}|{tracker.line or ""}`
	if lastTracker[player] ~= trackerKey then
		lastTracker[player] = trackerKey
		services.UiBridge.set(player, "TrackedQuest", tracker)
	end
	local level = levelOf(player)
	local journal = Model.journal(book, ctx, function(source)
		return Levels.forSource(level, source)
	end, os.time())
	local parts = { tostring(journal.tracked), tostring(journal.dailyDone) }
	for _, row in journal.quests do
		table.insert(parts, `{row.quest}|{row.step}|{row.reward}|{row.tracked}`)
	end
	local journalKey = table.concat(parts, "\n")
	if lastJournal[player] ~= journalKey then
		lastJournal[player] = journalKey
		services.UiBridge.set(player, "Journal", journal)
	end
end)

local settleSoon: (Player) -> () -- below: a hand-in asks for the next re-check

local function changed(player: Player)
	services.Saves.dirty(player)
	pushSoon(player)
end

-- Handing in ----------------------------------------------------------------------------

local function pay(player: Player, id: string, rewards: Model.Rewards, why: string)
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
		local ok, err = services.StoryFacts.set(player, fact)
		if not ok then
			warn(`[Quests] {player.Name} didn't get the fact {fact} for {id}: {err}`)
		end
	end
end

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
	local quest = Model.get(id)
	local plan = Model.plan(book, id, contextFor(player, book))
	if quest == nil or plan == nil then
		return false
	end
	local why = Flows.quest(id)
	-- The handed-over items can make room for the reward; every reward item is checked together.
	if not services.Inventory.canExchange(player, plan.takes, quest.rewards.items or {}, why) then
		return false
	end
	-- A full purse waits like a full bag, or the quest would finish without its dollars.
	local dollars = quest.rewards.dollars
	if dollars and not services.Wallet.canTake(player, dollars) then
		return false
	end
	local taken = {}
	for _, take in plan.takes do
		local ok, err = services.Inventory.take(player, take.key, take.count, why)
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
	pay(player, id, rewards, why)
	services.UiBridge.moment(player, "QUEST COMPLETE", quest.name)
	for _, fn in completedListeners do
		task.spawn(fn, player, id)
	end
	changed(player)
	settleSoon(player) -- the next quest may have unlocked
	return true
end

-- The one re-check: auto-starts, baselines, then quests that complete by themselves.
local function settle(player: Player)
	local book = books[player]
	if book == nil then
		return
	end
	local ctx = contextFor(player, book)
	local now = os.time()
	local dirty = Model.fillBaselines(book, ctx)
	for _, id in Model.autoStarts(book, ctx, now) do
		dirty = Model.take(book, id, ctx, now) or dirty
	end
	if dirty then
		services.Saves.dirty(player)
	end
	for _, id in Model.autoCompletes(book, ctx) do
		handIn(player, book, id)
	end
	pushSoon(player)
end
settleSoon = oncePerFrame(settle)

local function onLoaded(player: Player, save: any)
	local book, fixes = Model.repair(save[SECTION])
	save[SECTION] = book
	if #fixes > 0 then
		warn(`[Quests] repaired {player.UserId}'s quests: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	books[player] = book
	settleSoon(player) -- after every section's loader has run
end

-- Runs a Model change on the player's book and saves and shows it if it worked.
local function edit(player: Player, change: (Model.Data, string) -> (boolean, string?), id: string): (boolean, string?)
	local book = books[player]
	if book == nil then
		return false, "not loaded"
	end
	local ok, err = change(book, id)
	if ok then
		changed(player)
	end
	return ok, err
end

-- API ------------------------------------------------------------------------------------

function Quests.take(player: Player, id: string): (boolean, string?)
	local book = books[player]
	if book == nil then
		return false, "not loaded"
	end
	local ok, err = Model.take(book, id, contextFor(player, book), os.time())
	if ok then
		changed(player)
		settleSoon(player) -- what it asks may already hold
	end
	return ok, err
end

function Quests.abandon(player: Player, id: string): (boolean, string?)
	return edit(player, Model.abandon, id)
end

function Quests.turnIn(player: Player, npc: string): { string }
	local book = books[player]
	local handed = {}
	if book == nil then
		return handed
	end
	for _, id in Model.turnIns(book, npc, contextFor(player, book)) do
		if handIn(player, book, id) then
			table.insert(handed, id)
		end
	end
	return handed
end

function Quests.offers(player: Player, npc: string): { Model.Offer }
	local book = books[player]
	return if book then Model.offers(book, npc, contextFor(player, book), os.time()) else {}
end

-- Lifecycle ------------------------------------------------------------------------------

-- Hears every finished quest, after its rewards are paid.
function Quests.onCompleted(fn: (Player, string) -> ())
	table.insert(completedListeners, fn)
end

function Quests.init(registry)
	services = registry
	services.Saves.section(SECTION, Model.new)
end

function Quests.start()
	services.Saves.onLoaded(onLoaded)
	services.KillTallies.onChanged(function(player, npcType)
		if Model.countsKillsOf(npcType) then
			settleSoon(player)
		end
	end)
	services.StoryFacts.onChanged(settleSoon)
	services.Inventory.onChanged(settleSoon)
	services.Wallet.onChanged(settleSoon) -- room in the purse lets a waiting hand-in through
	services.Stables.onChanged(settleSoon)
	services.Experience.onLevelChanged(settleSoon)

	-- Daily and weekly quests come back, and the Journal's count resets, at the reset hour.
	task.spawn(function()
		while true do
			task.wait(math.max(1, Model.nextReset(os.time()) - os.time()))
			for player in books do
				settleSoon(player)
			end
		end
	end)

	local UiBridge = services.UiBridge
	UiBridge.on("Journal.Open", function(player)
		if books[player] == nil then
			return false, "not loaded"
		end
		lastJournal[player] = nil -- send it even if unchanged
		pushSoon(player)
		return true
	end)
	UiBridge.on("Journal.Track", function(player, payload)
		return edit(player, Model.track, payload.quest)
	end)
	UiBridge.on("Journal.Untrack", function(player, payload)
		return edit(player, Model.untrack, payload.quest)
	end)

	Players.PlayerRemoving:Connect(function(player)
		books[player] = nil
		lastTracker[player] = nil
		lastJournal[player] = nil
	end)
end

return Quests
