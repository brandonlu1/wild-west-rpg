--!strict
--[[
	XpBoosts (server)
	XP boosts on character XP (design p6): the XP Tonic, the 2x XP pass and a
	Round on the House. Experience multiplies every award by
	XpBoosts.multiplier before the live XpScale rounds it. Rules in
	Shared/Progression/Boosts, numbers in Tables/Boosts.

	Architecture: progression (server side).
	Flow: EagleShop (tonic, round), Purchases (the pass) -> XpBoosts ->
	Experience; XpBoosts -> Saves, UiBridge ("Boosts")

	  tonic  play time, not real time: the save section "boosts" keeps the
	         seconds left, which only run down while the player is in the game
	         (written every TICK_SECONDS, on buying and on leaving)
	  pass   while the 2x XP pass is owned (setPass, from Purchases)
	  round  real time, for everyone standing in the buyer's saloon
	         (Tables.Boosts.SALOONS, floors in Tables.TownGrid); this session
	         only, and a second round starts the time again

	The HUD bit Boosts lists what is running with the minutes left, updated
	when a boost changes and once a minute while a timed one runs; it closes
	when none is.

	For other services (none yields):
	  XpBoosts.multiplier(player)       -> number (1 with no boost)
	  XpBoosts.canAddTonic(player)      -> ok, error?   "not loaded", "full"
	  XpBoosts.addTonic(player)         -> ok, error?
	  XpBoosts.canRound(player)         -> ok, error?   "not loaded", "not in a saloon"
	  XpBoosts.roundFrom(player)        -> ok, error?   everyone in the buyer's saloon
	  XpBoosts.setPass(player, owned)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Boosts = require(ReplicatedStorage.Shared.Progression.Boosts)
local BoostsTable = require(ReplicatedStorage.Shared.Tables.Boosts)
local TownGrid = require(ReplicatedStorage.Shared.Tables.TownGrid)

local XpBoosts = {}

XpBoosts.Needs = { "Saves", "UiBridge" }

local SECTION = "boosts"
local TICK_SECONDS = 60

type Session = {
	loaded: boolean,
	tonicEndsAt: number, -- os.clock(); the clock only runs while they're here
	roundEndsAt: number,
	pass: boolean,
	showing: boolean, -- the HUD bit is up
}

local services -- every other service, by name (set in init)
local sessions: { [Player]: Session } = {}
local pushing: { [Player]: boolean } = {}

local function secondsLeft(endsAt: number): number
	return math.max(0, endsAt - os.clock())
end

-- The player's session, made on first need: the save or a pass can land before PlayerAdded reaches us.
local function sessionOf(player: Player): Session
	local session = sessions[player]
	if session == nil then
		session = { loaded = false, tonicEndsAt = 0, roundEndsAt = 0, pass = false, showing = false }
		sessions[player] = session
	end
	return session
end

local function stateOf(session: Session): Boosts.State
	return {
		tonicSeconds = secondsLeft(session.tonicEndsAt),
		roundSeconds = secondsLeft(session.roundEndsAt),
		pass = session.pass,
	}
end

-- The seconds of tonic left, written into the save when they changed.
local function saveTonic(player: Player, session: Session)
	local save = session.loaded and services.Saves.get(player)
	if not save then
		return
	end
	local seconds = math.ceil(secondsLeft(session.tonicEndsAt))
	if save[SECTION].tonicSeconds ~= seconds then
		save[SECTION].tonicSeconds = seconds
		services.Saves.dirty(player)
	end
end

local function show(player: Player)
	local session = sessions[player]
	if session == nil or player.Parent == nil then
		return
	end
	local rows = Boosts.rows(stateOf(session))
	if #rows > 0 then
		services.UiBridge.set(player, "Boosts", { boosts = rows })
		session.showing = true
	elseif session.showing then
		services.UiBridge.close(player, "Boosts")
		session.showing = false
	end
end

-- One HUD push per player per resumption cycle.
local function showSoon(player: Player)
	if pushing[player] then
		return
	end
	pushing[player] = true
	task.defer(function()
		pushing[player] = nil
		show(player)
	end)
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function saloonOf(player: Player): string?
	local root = rootOf(player)
	if root == nil then
		return nil
	end
	for _, building in BoostsTable.SALOONS do
		if TownGrid.floorAt(building, root.Position) then
			return building
		end
	end
	return nil
end

-- The tonic's seconds left after one more, or why it can't take one.
local function tonicAfter(player: Player): (number?, string?)
	local session = sessions[player]
	if session == nil or not session.loaded then
		return nil, "not loaded"
	end
	return Boosts.addTonic(secondsLeft(session.tonicEndsAt))
end

-- The saloon a round would be bought in, or why it can't be.
local function buyerSaloon(player: Player): (string?, string?)
	local session = sessions[player]
	if session == nil or not session.loaded then
		return nil, "not loaded"
	end
	local saloon = saloonOf(player)
	if saloon == nil then
		return nil, "not in a saloon"
	end
	return saloon, nil
end

-- API ----------------------------------------------------------------------------

function XpBoosts.multiplier(player: Player): number
	local session = sessions[player]
	if session == nil then
		return 1
	end
	local now = os.clock()
	return Boosts.multiplier({ tonic = session.tonicEndsAt > now, pass = session.pass, round = session.roundEndsAt > now })
end

function XpBoosts.canAddTonic(player: Player): (boolean, string?)
	local after, err = tonicAfter(player)
	return after ~= nil, err
end

function XpBoosts.addTonic(player: Player): (boolean, string?)
	local after, err = tonicAfter(player)
	if after == nil then
		return false, err
	end
	local session = sessions[player]
	session.tonicEndsAt = os.clock() + after
	saveTonic(player, session)
	showSoon(player)
	return true, nil
end

function XpBoosts.canRound(player: Player): (boolean, string?)
	local saloon, err = buyerSaloon(player)
	return saloon ~= nil, err
end

function XpBoosts.roundFrom(buyer: Player): (boolean, string?)
	local saloon, err = buyerSaloon(buyer)
	if saloon == nil then
		return false, err
	end
	local endsAt = os.clock() + BoostsTable.ROUND.seconds
	for player, session in sessions do
		if session.loaded and saloonOf(player) == saloon then
			session.roundEndsAt = endsAt
			showSoon(player)
			if player ~= buyer then
				services.UiBridge.toast(player, `{buyer.DisplayName} bought a round: {Boosts.ROUND_TEXT}`, "good")
			end
		end
	end
	services.UiBridge.toast(buyer, `A round on the house: {Boosts.ROUND_TEXT}`, "good")
	return true, nil
end

function XpBoosts.setPass(player: Player, owned: boolean)
	if player.Parent == nil then
		return
	end
	local session = sessionOf(player)
	if session.pass ~= owned then
		session.pass = owned
		showSoon(player)
	end
end

-- Lifecycle ------------------------------------------------------------------------

local function onLoaded(player: Player, save: any)
	local saved, fixes = Boosts.repair(save[SECTION])
	save[SECTION] = saved
	if #fixes > 0 then
		warn(`[XpBoosts] repaired {player.UserId}'s boosts: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	if player.Parent == nil then
		return -- already gone
	end
	local session = sessionOf(player)
	session.loaded = true
	session.tonicEndsAt = os.clock() + saved.tonicSeconds
	showSoon(player)
end

-- Once a minute while a timed boost runs: the tonic's time into the save, the minutes on the HUD.
local function tick()
	local now = os.clock()
	for player, session in sessions do
		if session.tonicEndsAt > 0 or session.roundEndsAt > 0 then
			saveTonic(player, session)
			show(player)
			-- Ran out: written and gone from the HUD, so nothing more to do.
			if session.tonicEndsAt <= now then
				session.tonicEndsAt = 0
			end
			if session.roundEndsAt <= now then
				session.roundEndsAt = 0
			end
		end
	end
end

function XpBoosts.init(registry)
	services = registry
	services.Saves.section(SECTION, Boosts.new)
end

function XpBoosts.start()
	Players.PlayerAdded:Connect(sessionOf)
	for _, player in Players:GetPlayers() do
		sessionOf(player)
	end
	services.Saves.onLoaded(onLoaded)
	services.Saves.onReleasing(function(player, _save)
		local session = sessions[player]
		if session then
			saveTonic(player, session)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		local session = sessions[player]
		if session then
			saveTonic(player, session) -- also here, whichever leave handler runs first
		end
		sessions[player] = nil
		pushing[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			tick()
		end
	end)
end

return XpBoosts
