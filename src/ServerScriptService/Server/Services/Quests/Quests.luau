--!strict
--[[
	Quests (server)
	Every player's quests: taken, moved on by what they do, handed in and paid.

	Architecture: NPCs and quests.
	Flow: Entities.onKilled, Inventory.onChanged, talk prompts -> Quests ->
	Experience, Wallet, Inventory (rewards); Quests -> UiBridge (the HUD's
	TrackedQuest, the Journal tab)

	The quests are data (Tables.Quests) and the rules Shared.Quests.Model; the
	progress lives in the player's save (section "quests").

	  kill      every player credited with a creature's kill (Entities.onKilled)
	  collect   checked against the inventory whenever it changes
	  talk, deliver, turn-in   Quests.talked(player, npc), which the townsfolk's
	            talk prompts will call; a delivery is taken from the bag then
	  escort    Quests.signal(player, "escort", key) from the escort system

	A quest with no hand-in completes on its last step; one with a hand-in
	completes when its townsperson is talked to. Completing pays its rewards
	(XP through Experience.award, dollars, items) in the same step that marks
	it done, without yielding, so they are paid once: rejoining, two
	requests at once or two players finishing together can't pay twice.
	Quests marked autoStart begin on their own once their level and needs
	are met (checked on join, on levelling up and after each quest).

	For other services (nil/false with "not loaded" until the save is in):
	  Quests.accept(player, id)          -> ok, error?
	  Quests.abandon(player, id)         -> ok, error?   story quests can't be dropped
	  Quests.talked(player, npc)         -> quest ids that npc offers now
	  Quests.signal(player, kind, key)   an objective another system finishes
	  Quests.isDone(player, id)          -> boolean

	Intents (Shared/Screens/Satchel): Journal.Open, Journal.Track { quest },
	Journal.Untrack { quest }.

	To build:
	  [ ] Talk prompts on the townsfolk that call Quests.talked and show offers (UI task)
	  [ ] The real Act 1 quests; escorts once NPCs can follow a route
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities) -- for its Kill type; the service comes from the registry
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
local Model = require(ReplicatedStorage.Shared.Quests.Model)

local Quests = {}

Quests.Needs = { "Saves", "UiBridge", "Entities", "Inventory", "Wallet", "Experience" }

local SECTION = "quests"

local services -- every other service, by name (set in init)
local books: { [Player]: Model.Data } = {} -- the save's own table, edited in place
local pushing: { [Player]: boolean } = {}

local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

local function countOf(player: Player): (string) -> number
	return function(key)
		return services.Inventory.countOf(player, key)
	end
end

local function rewardText(player: Player): (Model.Rewards) -> string
	local level = levelOf(player)
	return function(rewards)
		return Model.rewardText(rewards, function(source)
			return Levels.forSource(level, source)
		end, function(key)
			local def = Items[key]
			return if def then def.name else key
		end)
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
			services.UiBridge.set(player, "TrackedQuest", Model.tracker(book, countOf(player)))
			services.UiBridge.set(player, "Journal", Model.journal(book, countOf(player), rewardText(player)))
		end
	end)
end

local function changed(player: Player)
	services.Saves.dirty(player)
	pushSoon(player)
end

-- Rewards -----------------------------------------------------------------------------

local startAuto -- defined below; completing a quest can start the next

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
end

-- Completes a finished quest and pays it, in one step that can't yield.
local function finish(player: Player, book: Model.Data, id: string)
	local rewards = Model.complete(book, id)
	if rewards == nil then
		return
	end
	pay(player, id, rewards)
	local quest = Model.get(id)
	services.UiBridge.moment(player, "QUEST COMPLETE", if quest then quest.name else id)
	changed(player)
	startAuto(player, book)
end

-- Moves a quest on through its finished steps; completes it if nothing waits.
local function settle(player: Player, book: Model.Data, id: string)
	if Model.advance(book, id, countOf(player)) == "complete" then
		finish(player, book, id)
	end
	changed(player)
end

local function accept(player: Player, book: Model.Data, id: string): (boolean, string?)
	local ok, err = Model.accept(book, id, levelOf(player), os.time())
	if ok then
		settle(player, book, id) -- what it asks may be in hand already
	end
	return ok, err
end

function startAuto(player: Player, book: Model.Data)
	for _, id in Model.autoStarts(book, levelOf(player)) do
		accept(player, book, id)
	end
end

-- Events -------------------------------------------------------------------------------

local function onKilled(kill: Entities.Kill)
	for _, player in kill.killers do
		local book = books[player]
		if book then
			for _, id in Model.onKill(book, kill.type) do
				settle(player, book, id)
			end
		end
	end
end

-- Collect objectives follow the bag; only quests on such a step are checked.
local function onInventoryChanged(player: Player)
	local book = books[player]
	if book == nil then
		return
	end
	for id, active in book.active do
		local quest = Model.get(id)
		local step = quest and quest.steps[active.step]
		if step == nil then
			continue
		end
		for _, objective in step.objectives do
			if objective.kind == "collect" then
				settle(player, book, id)
				break
			end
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
	startAuto(player, book)
	for id in book.active do
		settle(player, book, id) -- collect objectives met while away
	end
	pushSoon(player)
	player:GetAttributeChangedSignal("Level"):Connect(function()
		local current = books[player]
		if current then
			startAuto(player, current)
		end
	end)
end

-- API ------------------------------------------------------------------------------------

function Quests.accept(player: Player, id: string): (boolean, string?)
	local book = books[player]
	if book == nil then
		return false, "not loaded"
	end
	return accept(player, book, id)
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

-- The player talked to `npc`: its talk objectives, deliveries and hand-ins.
function Quests.talked(player: Player, npc: string): { string }
	local book = books[player]
	if book == nil then
		return {}
	end
	local talk = Model.onTalk(book, npc)
	for _, delivery in talk.deliveries do
		local taken = services.Inventory.take(player, delivery.item, delivery.count, `quest:{delivery.quest}`)
		if taken and Model.delivered(book, delivery) then
			table.insert(talk.changed, delivery.quest)
		end
	end
	for _, id in talk.changed do
		settle(player, book, id)
	end
	for _, id in talk.turnIns do
		finish(player, book, id)
	end
	return Model.offers(book, npc, levelOf(player))
end

function Quests.signal(player: Player, kind: string, key: string)
	local book = books[player]
	if book == nil then
		return
	end
	for _, id in Model.signal(book, kind, key) do
		settle(player, book, id)
	end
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
	services.Entities.onKilled(onKilled)
	services.Inventory.onChanged(onInventoryChanged)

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
	end)
end

return Quests
