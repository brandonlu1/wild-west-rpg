--!strict
--[[
	Saves (server)
	Session-locked so rejoining can't dupe; versioned.

	Architecture: Underneath everything.
	Flow: Saves -> Player saves (Cloud.PlayerStore)

	Each player's save is one table held in memory while they play:

	  { version = VERSION, <section> = { ... }, ... }

	A service owns a section: it calls Saves.section(name, makeDefault) in
	init, and works on Saves.get(player)[name] directly (edits are saved;
	call Saves.dirty(player) after a change that matters, which saves it
	sooner on the next autosave and is how other code knows).

	  Saves.section(name, makeDefault)   declare a section (init only)
	  Saves.get(player)                  the save, or nil until it has loaded
	  Saves.waitFor(player, seconds?)    yields until loaded (nil on timeout or leave)
	  Saves.onLoaded(fn(player, save))   after a load, before anything else uses it.
	                                     Listeners run in the order they registered.
	                                     Every init runs before any start, each in Needs
	                                     order, so a listener registered in start runs after
	                                     every init-registered one and after those its Needs
	                                     registered in start; one registered in init only
	                                     after its Needs' init-registered ones
	  Saves.onReleasing(fn(player, save)) just before the last save on leave
	  Saves.dirty(player)                something changed
	  Saves.canWrite(player)             false once their last save is on its way (or lost,
	                                     or not loaded): a change made then may not land
	  Saves.saveNow(player)              -> written? Yields; writes the save now. False if it
	                                     didn't land (or another server took it): callers that
	                                     must not lose a change (Robux receipts) try again later.
	                                     True offline: there is nothing to write to
	  Saves.isOffline()                  true when saving is off (Studio without API access)
	  Saves.post(userId, name, value, has?) -> "left" | "taken" | "failed". Leaves mail
	                                     on any player's key, wherever they are, without
	                                     touching their save (PlayerStore.post). Kept for
	                                     good, never consumed. Nobody is told, even one
	                                     who is here: that is the caller's job. Yields
	  Saves.mail(player)                 -> { name -> value } as of their load

	Lifecycle
	  join      PlayerStore.load takes the key's lock. If another server holds
	            it (the player has just come from there), retry every few
	            seconds; that server lets go as its last save lands, or the
	            lock goes stale after PlayerStore.LOCK_SECONDS. A player who
	            can't be loaded is kicked rather than given an empty save
	            that would overwrite theirs.
	  play      autosave every AUTOSAVE seconds (also refreshes the lock)
	  leave     onReleasing, then a last save that releases the lock (tried
	            RELEASE_TRIES times before giving up). Each player is
	            released once, however many times leave and shutdown ask. A
	            rejoin to this same server waits for that save first.
	  shutdown  BindToClose releases everyone and waits until every last
	            save is done (up to ~25 s)
	  lost      if another server has taken the key, this one stops saving
	            that player and kicks them, so the two copies never merge

	Versions: VERSION goes up when the save's shape changes; MIGRATIONS[n]
	turns a version n-1 save into version n. Saves made by a newer version
	of the game than this server are refused (kick), never downgraded.

	Studio: without "Enable Studio Access to API Services" the DataStore
	can't be reached, so Saves runs offline: everyone starts fresh and
	nothing is written (one warning in Output).
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local PlayerStore = require(script.Parent.Parent.Parent.Cloud.PlayerStore)

local Saves = {}

local VERSION = 1
local AUTOSAVE = 60
-- While another server holds the key: retry long enough to outlast a
-- crashed server's lock (PlayerStore.LOCK_SECONDS), so the player waits it
-- out once instead of being kicked again and again. A normal server hop
-- lets go within seconds.
local LOAD_RETRY = 6
local LOAD_TRIES = math.ceil(PlayerStore.LOCK_SECONDS / LOAD_RETRY) + 2
local CLOSE_WAIT = 25
local RELEASE_TRIES = 3 -- the last save matters most: try it again before giving up
local RELEASE_RETRY = 3 -- seconds between those tries

-- MIGRATIONS[n](save) turns a version n-1 save into version n, in place.
-- Moving purchases also means updating Purchases' gift check, which reads saves as stored.
local MIGRATIONS: { [number]: (any) -> () } = {
	[1] = function(_save) end, -- version 0 is "never saved"; nothing to move
}

type Profile = {
	save: any,
	mail: { [string]: string },
	offline: boolean,
	dirty: boolean,
	lost: boolean,
	released: boolean, -- the last save has started (leave and shutdown both ask)
}

local sections: { [string]: () -> any } = {}
local profiles: { [Player]: Profile } = {}
local releasing: { [number]: boolean } = {} -- userIds whose last save is in flight
local loadedListeners: { (Player, any) -> () } = {}
local releasingListeners: { (Player, any) -> () } = {}

local store: any = nil
local offline = false

local function call(listeners: { (Player, any) -> () }, player: Player, save: any)
	for _, fn in listeners do
		local ok, err = pcall(fn, player, save)
		if not ok then
			warn(`[Saves] a listener failed for {player.UserId}: {err}`)
		end
	end
end

local function goOffline(reason: string)
	if not offline then
		offline = true
		warn(`[Saves] saving is OFF: {reason}. Players start fresh and nothing is written.`)
	end
end

local function openStore()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(PlayerStore.STORE_NAME)
	end)
	if not ok then
		goOffline(tostring(result))
		return
	end
	store = PlayerStore.new({ store = result, jobId = if game.JobId ~= "" then game.JobId else "studio" })
end

-- Brings a loaded save up to VERSION and fills in missing sections.
-- Returns nil if the save is from a newer game version.
local function prepare(raw: any): any
	local save = if type(raw) == "table" then raw else { version = 0 }
	local version = tonumber(save.version) or 0
	if version > VERSION then
		return nil
	end
	for v = version + 1, VERSION do
		MIGRATIONS[v](save)
		save.version = v
	end
	for name, makeDefault in sections do
		if save[name] == nil then
			save[name] = makeDefault()
		end
	end
	return save
end

local function kick(player: Player, why: string)
	if player.Parent then
		player:Kick(why)
	end
end

local function load(player: Player)
	local userId = player.UserId
	while releasing[userId] do -- a rejoin: let the last save land first
		task.wait(0.5)
	end

	local raw, status, mail = nil, "ok", nil
	if not offline and store then
		for try = 1, LOAD_TRIES do
			local message
			raw, status, message, mail = store:load(PlayerStore.keyFor(userId))
			if status == "error" and message and string.find(message, "API", 1, true) and RunService:IsStudio() then
				goOffline("Studio has no access to API services")
				raw, status = nil, "ok"
				break
			end
			if status == "ok" or player.Parent == nil then
				break
			end
			if try < LOAD_TRIES then
				task.wait(LOAD_RETRY)
			end
		end
	end
	if player.Parent == nil then
		-- Left while loading: let go of the lock we may have taken.
		if status == "ok" and not offline and store then
			store:save(PlayerStore.keyFor(userId), raw, true)
		end
		return
	end
	if status ~= "ok" then
		kick(player, "We couldn't open your save just now. Please rejoin in a minute.")
		return
	end
	local save = prepare(raw)
	if save == nil then
		if store then
			store:save(PlayerStore.keyFor(userId), raw, true) -- keep it untouched, let go
		end
		kick(player, "This server is older than your save. Please rejoin.")
		return
	end

	local profile: Profile = { save = save, mail = mail or {}, offline = offline, dirty = false, lost = false, released = false }
	profiles[player] = profile
	call(loadedListeners, player, save)
	player:SetAttribute("SaveLoaded", true)
end

local function write(player: Player, profile: Profile, release: boolean): boolean
	if profile.offline or profile.lost or store == nil then
		return true
	end
	local status = store:save(PlayerStore.keyFor(player.UserId), profile.save, release)
	if status == "ok" then
		profile.dirty = false
		return true
	end
	if status == "lost" then
		profile.lost = true
		warn(`[Saves] {player.UserId}'s save was taken by another server; this copy stops saving`)
		kick(player, "Your save was opened somewhere else.")
	else
		warn(`[Saves] saving {player.UserId} failed; will try again`)
	end
	return false
end

local function release(player: Player)
	local profile = profiles[player]
	if profile == nil or profile.released then
		return -- gone, or its last save is already on the way
	end
	profile.released = true
	local userId = player.UserId
	releasing[userId] = true
	call(releasingListeners, player, profile.save)
	for try = 1, RELEASE_TRIES do
		if write(player, profile, true) then
			break
		elseif try == RELEASE_TRIES then
			warn(`[Saves] {userId}'s last save failed {RELEASE_TRIES} times; changes since the last autosave are lost`)
		else
			task.wait(RELEASE_RETRY)
		end
	end
	profiles[player] = nil
	releasing[userId] = nil
end

-- API ----------------------------------------------------------------------

function Saves.section(name: string, makeDefault: () -> any)
	assert(sections[name] == nil, `Saves: section {name} declared twice`)
	assert(name ~= "version", "Saves: 'version' is not a section name")
	sections[name] = makeDefault
end

function Saves.get(player: Player): any
	local profile = profiles[player]
	return profile and profile.save
end

function Saves.waitFor(player: Player, seconds: number?): any
	local limit = os.clock() + (seconds or 60)
	while profiles[player] == nil and player.Parent ~= nil and os.clock() < limit do
		task.wait(0.2)
	end
	return Saves.get(player)
end

function Saves.onLoaded(fn: (Player, any) -> ())
	table.insert(loadedListeners, fn)
	for player, profile in profiles do -- anyone already loaded
		task.spawn(fn, player, profile.save)
	end
end

function Saves.onReleasing(fn: (Player, any) -> ())
	table.insert(releasingListeners, fn)
end

function Saves.dirty(player: Player)
	local profile = profiles[player]
	if profile then
		profile.dirty = true
	end
end

function Saves.canWrite(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and not profile.lost and not releasing[player.UserId]
end

function Saves.saveNow(player: Player): boolean
	if not Saves.canWrite(player) then
		return false -- leaving: the last save, already on its way, carries the change
	end
	return write(player, profiles[player], false)
end

function Saves.isOffline(): boolean
	return offline
end

function Saves.post(userId: number, name: string, value: string, has: ((any) -> boolean)?): "left" | "taken" | "failed"
	if offline or store == nil then
		return "left" -- nothing is kept: whoever is here gets it directly
	end
	return store:post(PlayerStore.keyFor(userId), name, value, has)
end

function Saves.mail(player: Player): { [string]: string }
	local profile = profiles[player]
	return if profile then profile.mail else {}
end

-- Lifecycle -----------------------------------------------------------------

function Saves.init(_registry)
	openStore()
end

function Saves.start()
	Players.PlayerAdded:Connect(function(player)
		load(player)
	end)
	for _, player in Players:GetPlayers() do
		if profiles[player] == nil then
			task.spawn(load, player)
		end
	end
	Players.PlayerRemoving:Connect(release)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			for player, profile in profiles do
				-- Every profile, dirty or not: the write also refreshes the lock.
				task.spawn(write, player, profile, false)
			end
		end
	end)

	game:BindToClose(function()
		for player in profiles do
			task.spawn(release, player)
		end
		-- Wait for every last save, including ones leaving started first.
		local limit = os.clock() + CLOSE_WAIT
		while next(profiles) ~= nil and os.clock() < limit do
			task.wait(0.25)
		end
	end)
end

return Saves
