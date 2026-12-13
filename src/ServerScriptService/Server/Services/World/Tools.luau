--!strict
--[[
	Tools (server): the tool in each player's hands (design p5; T43).

	What each tool does is data in Tables.Tools, the rules are in
	Shared.Tools.Rules, and this service decides. The hands hold one thing,
	written on the character for every client to draw (ToolController):
	  Tool    item key of the tool in the hands; nil: none
	  ToolAt  server time it came out or its use began

	The hotbar's tool key (ToolRequest: hold, stow, use) means the tool worn
	in the Inventory's Tool slot. A tool comes out only while the player is
	up, not stunned, carries it (bag or worn: Inventory.carries), is at its
	item level, and has neither gun out. Drawing a gun, or the tool leaving
	the bag (sold, vaulted, traded), puts it away.

	Uses now:
	  drink  the worn tonic is used up at once (Inventory.useWorn), the clip
	         keeps the hands busy, and the heal (Tables.Tools; more with the
	         apothecary's Potent skill) comes back over a few seconds from
	         the chug, never past MaxHealth. A new tonic restarts the heal.
	         The drink can't be lost: a gun drawn mid-clip ends the clip, not
	         the heal.
	  mine   the ore veins take the pick out and need it in the hands
	         (Services/World/Mining)
	  light, lens  drawn on the clients while held (ToolController)
	The rest are held only: their features take them out through
	Tools.takeOut (Tables.Tools `later`; docs/tools.md).

	For other services:
	  Tools.takeOut(player, key)  -> ok, error?   puts that tool in the hands,
	      telling the player why not ("hands full", "not carried", "level";
	      "busy" and "down" quietly); a key that can't be held is a bug
	  Tools.putAway(player)       the hands are emptied (a drink plays on)
	  Tools.inHand(player)        -> item key held, or nil (nil while drinking)

	Architecture: the world (server side).
	Flow: ToolController -> ToolRequest -> Tools -> Inventory; Mining -> Tools
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local Rules = require(ReplicatedStorage.Shared.Tools.Rules)

local Tools = {}

Tools.Needs = { "Inventory", "UiBridge", "Skills", "StatusEffects", "DamageChain" }

local HEAL_TICK = 0.25 -- seconds between a tonic's heal steps
local POTENT_STAT = "tonicHealing" -- the apothecary's Potent skill (Tables.SkillTrees)
local GUN_ATTRIBUTES = { "Armed", "LongOut" } -- a gun out (Shared.Movement): the hands are taken

local services
local heals: { [Player]: {} } = {} -- the heal running for each player (a token: a new tonic replaces it)
local watches: { [Player]: { RBXScriptConnection } } = {}

local function holding(character: Model): string?
	local key = character:GetAttribute(Rules.TOOL)
	return if type(key) == "string" then key else nil
end

local function setHeld(character: Model, key: string?)
	character:SetAttribute(Rules.TOOL, key)
	character:SetAttribute(Rules.TOOL_AT, if key then Workspace:GetServerTimeNow() else nil)
end

local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

local function tell(player: Player, err: string, key: string)
	local def = Items[key]
	if err == "hands full" then
		services.UiBridge.toast(player, "Put your gun away first", "bad")
	elseif err == "not carried" then
		services.UiBridge.toast(player, `You need a {def.name}`, "bad")
	elseif err == "level" then
		services.UiBridge.toast(player, `The {def.name} opens at level {def.level}`, "bad")
	end
end

-- Why the player can't take `key` in hand now, or nil.
local function refusal(player: Player, character: Model, key: string, needs: number): string?
	if services.DamageChain.livingHumanoid(player) == nil or services.StatusEffects.isStunned(player) then
		return "down"
	end
	local held = holding(character)
	if held ~= nil and Rules.usedFromSlot(held) then
		return "busy" -- mid-drink
	end
	if not Rules.handsFree(character) then
		return "hands full"
	end
	if services.Inventory.carries(player, key) < needs then
		return "not carried"
	end
	if levelOf(player) < (Items[key].level or 1) then
		return "level"
	end
	return nil
end

function Tools.takeOut(player: Player, key: string): (boolean, string?)
	assert(Rules.holdable(key), `Tools.takeOut: {key} is not a tool the hands hold (Tables.Tools)`)
	local character = player.Character
	if character == nil then
		return false, "down"
	end
	if holding(character) == key then
		return true, nil
	end
	local err = refusal(player, character, key, 1)
	if err then
		tell(player, err, key)
		return false, err
	end
	setHeld(character, key)
	return true, nil
end

function Tools.putAway(player: Player)
	local character = player.Character
	local held = character and holding(character)
	if character and held and not Rules.usedFromSlot(held) then
		setHeld(character, nil)
	end
end

function Tools.inHand(player: Player): string?
	local character = player.Character
	local held = character and holding(character)
	return if held and not Rules.usedFromSlot(held) then held else nil
end

-- Gives back `total` health over `seconds`, in steps, while the drinker lives in the same body.
local function heal(player: Player, character: Model, total: number, seconds: number)
	local token = {}
	heals[player] = token
	local steps = math.max(1, math.round(seconds / HEAL_TICK))
	for _ = 1, steps do
		local humanoid = services.DamageChain.livingHumanoid(player)
		if heals[player] ~= token or player.Character ~= character or humanoid == nil then
			return
		end
		humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + total / steps)
		task.wait(seconds / steps)
	end
	if heals[player] == token then
		heals[player] = nil
	end
end

-- Drinks one of the worn `key` (Tables.Tools use "drink").
local function drink(player: Player, character: Model, key: string)
	local err = refusal(player, character, key, 1)
	if err == nil and holding(character) ~= nil then
		err = "busy"
	end
	if err then
		tell(player, err, key)
		return
	end
	local used, why = services.Inventory.useWorn(player, Rules.SLOT, "drink")
	if not used then
		warn(`Tools: {player.Name}'s {key} not used up: {why}`)
		return
	end
	setHeld(character, key)
	local startedAt = character:GetAttribute(Rules.TOOL_AT)
	local def = Rules.def(key) :: any
	local total = Rules.healing(key, services.Skills.statBonus(player, POTENT_STAT))
	task.delay(def.healAt, heal, player, character, total, def.healSeconds)
	task.delay(Rules.useSeconds(key), function()
		if character:GetAttribute(Rules.TOOL_AT) == startedAt then
			setHeld(character, nil)
		end
	end)
end

local function onRequest(player: Player, op: any)
	local character = player.Character
	if character == nil then
		return
	end
	if op == "stow" then
		Tools.putAway(player)
		return
	end
	local worn = services.Inventory.worn(player, Rules.SLOT)
	if op == "hold" and Rules.holdable(worn) then
		Tools.takeOut(player, worn :: string)
	elseif op == "use" and Rules.usedFromSlot(worn) then
		drink(player, character, worn :: string)
	end
end

-- A gun drawn takes the hands: the tool goes away (a drink's clip ends; its heal plays on).
local function follow(player: Player, character: Model)
	for _, connection in watches[player] or {} do
		connection:Disconnect()
	end
	local list = {}
	for _, attribute in GUN_ATTRIBUTES do
		table.insert(
			list,
			character:GetAttributeChangedSignal(attribute):Connect(function()
				if character:GetAttribute(attribute) == true and holding(character) ~= nil then
					setHeld(character, nil)
				end
			end)
		)
	end
	watches[player] = list
end

-- The held tool left the bag and the slot (sold, vaulted, traded): it goes away.
local function onInventoryChanged(player: Player)
	local held = Tools.inHand(player)
	if held and services.Inventory.carries(player, held) <= 0 then
		Tools.putAway(player)
	end
end

local function forget(player: Player)
	for _, connection in watches[player] or {} do
		connection:Disconnect()
	end
	watches[player] = nil
	heals[player] = nil
end

function Tools.init(registry)
	services = registry
end

function Tools.start()
	Net.on("ToolRequest", onRequest)
	services.Inventory.onChanged(onInventoryChanged)
	local function join(player: Player)
		player.CharacterAdded:Connect(function(character)
			follow(player, character)
		end)
		if player.Character then
			follow(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(forget)
	for _, player in Players:GetPlayers() do
		join(player)
	end
end

return Tools
