--!strict
--[[
	Quests (server)
	Every player's open-world quests: taken, checked live, handed in and paid.

	Architecture: NPCs and quests.
	Flow: KillTallies, Inventory, StoryFacts, Stables, levels -> Quests ->
	Experience, Eagles, Wallet, Inventory, StoryFacts (rewards); Quests ->
	UiBridge (the HUD's TrackedQuest, the Quests tab)

	A quest is a checklist checked live (the user's design, 2026-12-06): the
	data is Tables.Quests, the rules Shared.Quests.Model and .Conditions, and
	the save (section "quests") holds only what is taken, the kill tally when
	it was taken, what is done and what is tracked.

	One re-check per player per frame does everything: quests marked
	autoStart take themselves (daily jobs left from yesterday are dropped
	first), kill baselines are filled in, and quests with no hand-in complete
	the moment their checklist holds. It runs after
	anything the checklist reads changes (the bag, a kill of a creature some
	quest counts, a story fact, the stable, the level), never in the middle of
	a hand-in. The HUD's tracked quest and the Quests tab are sent only when what
	they show has changed (or the Quests tab is opened).

	Handing in re-checks the checklist and that every reward item will fit
	once the handed-over items are gone (bag or overflow), takes the items, records the quest done and pays (XP,
	dollars, items, story facts) in one step that can't yield, so rewards are
	paid once: rejoining, two requests at once or two players finishing
	together can't pay twice. A quest can't be taken while the player's kill
	tallies haven't loaded (Model.take), so a baseline never starts from zero.

	For other services (the townsfolk's talks call these, Npc/Dialogue;
	nil/false with "not loaded" until the save is in):
	  Quests.take(player, id)        -> ok, error?
	  Quests.abandon(player, id)     -> ok, error?   story quests can't be dropped
	  Quests.turnIn(player, npc)     -> ids handed in to that townsperson
	  Quests.claim(player, id, at)   -> ok, error?   one quest handed in where it says: a
	                                  townsperson, Quests.BOARD or .TAB; error
	                                  Quests.NO_ROOM when the reward won't fit
	  Quests.status(player, id)      -> where it stands (Model.status), "not loaded"
	  Quests.card(player, id)        -> the quest as a talk offers it, nil until loaded
	  Quests.board(player)           the job board's posters, nil until loaded
	  Quests.finished(player)        -> jobs, story quests finished; nil until loaded
	  Quests.extendView(key, fn(player))  another service's part of the Quests tab's data
	  Quests.refresh(player)         send the tab again if it changed
	  Quests.onChanged(fn(player))   after the player's quests or their progress change
	  Quests.offers(player, npc)     -> { { quest, locked, reasons } } what they offer now
	  Quests.onCompleted(fn(player, id))  every finished quest, after its rewards

	Intents (Shared/Screens/Satchel): Quests.Open, Quests.Track { quest },
	Quests.Untrack { quest }, Quests.Abandon { quest }, Quests.Claim { quest }
	(daily jobs).

	To build:
	  [ ] Missions: the Missions place sets a story fact when one is finished
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Conditions = require(ReplicatedStorage.Shared.Quests.Conditions)
local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
local Model = require(ReplicatedStorage.Shared.Quests.Model)
local EaglesTable = require(ReplicatedStorage.Shared.Tables.Eagles)
local QuestTable = require(ReplicatedStorage.Shared.Tables.Quests)
local Story = require(ReplicatedStorage.Shared.Tables.Story)
local Words = require(ReplicatedStorage.Shared.Notices.Words)

local Quests = {}

Quests.Needs = { "Saves", "UiBridge", "Inventory", "Wallet", "Eagles", "Experience", "Stables", "KillTallies", "StoryFacts" }

local SECTION = "quests"

Quests.NO_ROOM = "No room for the reward. Clear space in your bag."

local services -- every other service, by name (set in init)
local completedListeners: { (Player, string) -> () } = {}
local changeListeners: { (Player) -> () } = {}
local viewParts: { [string]: (Player) -> any } = {}
local books: { [Player]: Model.Data } = {} -- the save's own table, edited in place
local lastTracker: { [Player]: string } = {}
local lastView: { [Player]: string } = {}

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

local function pricesFor(player: Player): Model.Prices
	local level = levelOf(player)
	return {
		xp = function(source)
			return Levels.forSource(level, source)
		end,
		eagles = function(source)
			return EaglesTable.earnings[source].eagles or 0
		end,
	}
end

local function viewOf(player: Player, book: Model.Data, ctx: Conditions.Context): { [string]: any }
	local view = Model.view(book, ctx, pricesFor(player), os.time())
	view.chapters = Model.chapters(book, Story.chapters)
	for key, part in viewParts do
		view[key] = part(player)
	end
	return view
end

-- Sends the tracked quest and the Quests tab, each only if it changed.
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
	local view = viewOf(player, book, ctx)
	local viewKey = HttpService:JSONEncode(view)
	if lastView[player] ~= viewKey then
		lastView[player] = viewKey
		services.UiBridge.set(player, "Quests", view)
	end
	for _, fn in changeListeners do
		task.spawn(fn, player)
	end
end)

local settleSoon: (Player) -> () -- below: a hand-in asks for the next re-check

local function changed(player: Player)
	services.Saves.dirty(player)
	pushSoon(player)
end

-- Handing in ----------------------------------------------------------------------------

-- Pays a quest's rewards; returns what it paid and the first item it gave, for the title card.
local function pay(player: Player, id: string, rewards: Model.Rewards, why: string): (Words.Paid, string?)
	local paid: Words.Paid = {}
	if rewards.xp then
		local xp, err = services.Experience.award(player, rewards.xp)
		if xp == nil then
			warn(`[Quests] {player.Name} got no XP for {id}: {err}`)
		else
			paid.xp = xp
		end
	end
	if rewards.dollars then
		local ok, err = services.Wallet.pay(player, rewards.dollars, why)
		if not ok then
			warn(`[Quests] {player.Name} got no dollars for {id}: {err}`)
		else
			paid.dollars = rewards.dollars
		end
	end
	if rewards.eagles then
		local eagles, err = services.Eagles.earn(player, rewards.eagles)
		if eagles == nil then
			warn(`[Quests] {player.Name} got no Eagles for {id}: {err}`)
		else
			paid.eagles = eagles
		end
	end
	local shownItem: string? = nil
	for _, item in rewards.items or {} do
		local result, err = services.Inventory.grant(player, item.key, item.count, why)
		if result == nil then
			warn(`[Quests] {player.Name} got no {item.key} for {id}: {err}`)
		elseif shownItem == nil then
			shownItem = item.key
		end
	end
	for _, fact in rewards.facts or {} do
		local ok, err = services.StoryFacts.set(player, fact)
		if not ok then
			warn(`[Quests] {player.Name} didn't get the fact {fact} for {id}: {err}`)
		end
	end
	return paid, shownItem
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
		local ok, err, records = services.Inventory.take(player, take.key, take.count, why)
		if not ok then
			-- Counted just above without a yield, so this is a broken invariant.
			services.Inventory.giveBack(player, taken, `unquest:{id}`)
			warn(`[Quests] {player.Name} couldn't hand in {id}: taking {take.count} {take.key} failed ({err})`)
			return false
		end
		table.move(records :: { any }, 1, #(records :: { any }), #taken + 1, taken)
	end
	local rewards = Model.finish(book, id, os.time())
	if rewards == nil then
		services.Inventory.giveBack(player, taken, `unquest:{id}`)
		warn(`[Quests] {player.Name}'s {id} was no longer taken at hand-in; items given back`)
		return false
	end
	local paid, item = pay(player, id, rewards, why)
	services.UiBridge.moment(player, Words.questDone(quest.name, paid, item))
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
	local dirty = Model.expireDailies(book, now)
	dirty = Model.fillBaselines(book, ctx) or dirty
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

-- Hands in one quest where it is collected: a townsperson, the job board, or the Quests tab.
function Quests.claim(player: Player, id: string, at: string): (boolean, string?)
	local book = books[player]
	if book == nil then
		return false, "Still loading your save."
	end
	local quest = Model.get(id)
	if quest == nil or quest.turnIn ~= at then
		return false, "You can't collect that here."
	end
	if Model.plan(book, id, contextFor(player, book)) == nil then
		return false, "Not finished yet."
	end
	if not handIn(player, book, id) then
		return false, Quests.NO_ROOM
	end
	return true, nil
end

function Quests.board(player: Player): { any }?
	local book = books[player]
	return if book then Model.board(book, contextFor(player, book), pricesFor(player), os.time()) else nil
end

function Quests.finished(player: Player): (number?, number?)
	local book = books[player]
	if book == nil then
		return nil, nil
	end
	return Model.finished(book)
end

function Quests.extendView(key: string, part: (Player) -> any)
	assert(viewParts[key] == nil, `Quests: '{key}' is added twice`)
	viewParts[key] = part
end

function Quests.refresh(player: Player)
	pushSoon(player)
end

function Quests.status(player: Player, id: string): string
	local book = books[player]
	return if book then Model.status(book, id, contextFor(player, book), os.time()) else "not loaded"
end

function Quests.card(player: Player, id: string): Model.Card?
	local book = books[player]
	return if book then Model.card(book, id, contextFor(player, book), pricesFor(player)) else nil
end

function Quests.onChanged(fn: (Player) -> ())
	table.insert(changeListeners, fn)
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

	-- Daily and weekly quests come back, and the Quests tab's count resets, at the reset hour.
	task.spawn(function()
		while true do
			task.wait(math.max(1, Model.nextReset(os.time()) - os.time()))
			for player in books do
				settleSoon(player)
			end
		end
	end)

	local UiBridge = services.UiBridge
	UiBridge.on("Quests.Open", function(player)
		if books[player] == nil then
			return false, "not loaded"
		end
		lastView[player] = nil -- send it even if unchanged
		pushSoon(player)
		return true
	end)
	UiBridge.on("Quests.Track", function(player, payload)
		return edit(player, Model.track, payload.quest)
	end)
	UiBridge.on("Quests.Untrack", function(player, payload)
		return edit(player, Model.untrack, payload.quest)
	end)
	UiBridge.on("Quests.Abandon", function(player, payload)
		return edit(player, Model.abandon, payload.quest)
	end)
	UiBridge.on("Quests.Claim", function(player, payload)
		return Quests.claim(player, payload.quest, QuestTable.TAB)
	end)

	Players.PlayerRemoving:Connect(function(player)
		books[player] = nil
		lastTracker[player] = nil
		lastView[player] = nil
	end)
end

return Quests
