--!strict
--[[
	Tools (server): the tool in each player's hands (design p5; T43).

	What each tool does is data in Tables.Tools, the rules are in
	Shared.Tools.Rules, and this service decides. The hands hold one thing,
	written on the character (Tool, ToolAt: docs/tools.md) for every client
	to draw (ToolController).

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
	  place  the camp kit and bear trap: the clip plays where the player
	         stands, and once it sets the first piece down their service
	         (onPlace) builds it. Moving off, a gun drawn, a stun or a fall
	         before then cancels it; nothing is used up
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
	  Tools.inHand(player)        -> item key held, or nil (nil during a use)
	  Tools.onPlace(key, placer)  a "place" tool's service, from its init:
	      placer.refusal(site)?         why it can't go there, told the player
	      placer.setDown(player, site)  the clip has set the first piece down
	      placer.clear(player)          take away all of theirs: they left, or
	                                    the tool left their bag
	  Tools.buildProp(prop, frame)  a placed prop as a model
	  Tools.buildPiece(site, i)     the site's i-th piece, where the clip puts it
	  Tools.ownerPrompt(owner, part, action, object, use)  a prompt on
	      something placed, which only its owner sees and can use

	Architecture: the world (server side).
	Flow: ToolController -> ToolRequest -> Tools -> Inventory; Camps, BearTraps, Mining -> Tools
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local BoxProp = require(ReplicatedStorage.Shared.Util.BoxProp)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local NpcGround = require(ReplicatedStorage.Shared.Util.NpcGround)
local Placement = require(ReplicatedStorage.Shared.Tools.Placement)
local Rules = require(ReplicatedStorage.Shared.Tools.Rules)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)

local Tools = {}

Tools.Needs = { "Inventory", "UiBridge", "Skills", "StatusEffects", "DamageChain", "Experience", "Entities", "PlayerHitboxes" }

local HEAL_TICK = 0.25 -- seconds between a tonic's heal steps
local POTENT_STAT = "tonicHealing" -- the apothecary's Potent skill (Tables.SkillTrees)
local PROMPT_KEY = Enum.KeyCode.G -- the default, E, is the roll
local PROMPT_PAD = Enum.KeyCode.DPadRight -- the default, X, is the crouch
local PROMPT_HOLD = 0.5 -- seconds: packing up is never a stray tap
local PROMPT_REACH = 8 -- studs the prompt shows from
local PROMPT_SLACK = 4 -- studs of lag allowed past that when it is used

-- What a "place" tool is about to set down: the spot under the player, and
-- the use clip's pieces with where each goes (Tools.Placement).
export type Site = { anchor: CFrame, pieces: { Placement.Piece }, frames: { CFrame } }
export type Placer = {
	refusal: ((site: Site) -> string?)?,
	setDown: (player: Player, site: Site) -> (),
	clear: (player: Player) -> (),
}

local services
local heals: { [Player]: {} } = {} -- the heal running for each player (a token: a new tonic replaces it)
local watches: { [Player]: { RBXScriptConnection } } = {}
local placers: { [string]: Placer } = {} -- by tool key

local function setHeld(character: Model, key: string?)
	character:SetAttribute(Rules.TOOL, key)
	character:SetAttribute(Rules.TOOL_AT, if key then Workspace:GetServerTimeNow() else nil)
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
local function refusal(player: Player, character: Model, key: string): string?
	if services.DamageChain.livingHumanoid(player) == nil or services.StatusEffects.isStunned(player) then
		return "down"
	end
	local held = Rules.held(character)
	if held ~= nil and Rules.usedFromSlot(held) then
		return "busy" -- mid-drink
	end
	if not Rules.handsFree(character) then
		return "hands full"
	end
	if services.Inventory.carries(player, key) < 1 then
		return "not carried"
	end
	if (services.Experience.level(player) or 1) < (Items[key].level or 1) then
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
	if Rules.held(character) == key then
		return true, nil
	end
	local err = refusal(player, character, key)
	if err then
		tell(player, err, key)
		return false, err
	end
	setHeld(character, key)
	return true, nil
end

function Tools.putAway(player: Player)
	local character = player.Character
	local held = character and Rules.held(character)
	if character and held and not Rules.usedFromSlot(held) then
		setHeld(character, nil)
	end
end

function Tools.inHand(player: Player): string?
	local character = player.Character
	local held = character and Rules.held(character)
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

-- Why `key` can't be used from the slot now (hands must be empty), or nil.
local function useRefusal(player: Player, character: Model, key: string): string?
	local err = refusal(player, character, key)
	if err == nil and Rules.held(character) ~= nil then
		return "busy"
	end
	return err
end

-- Empties the hands if the use begun at `startedAt` is still the one in them.
local function endUse(character: Model, startedAt: number)
	if character:GetAttribute(Rules.TOOL_AT) == startedAt then
		setHeld(character, nil)
	end
end

-- Keeps the hands on `key` for its use clip. Returns the use's start, which
-- the character's ToolAt keeps until the use ends or something cuts it short.
local function beginUse(character: Model, key: string): number
	setHeld(character, key)
	local startedAt = character:GetAttribute(Rules.TOOL_AT) :: number
	task.delay(Rules.useSeconds(key), endUse, character, startedAt)
	return startedAt
end

-- Drinks one of the worn `key` (Tables.Tools use "drink").
local function drink(player: Player, character: Model, key: string)
	local err = useRefusal(player, character, key)
	if err then
		tell(player, err, key)
		return
	end
	local used, why = services.Inventory.useWorn(player, Rules.SLOT, "drink")
	if not used then
		warn(`Tools: {player.Name}'s {key} not used up: {why}`)
		return
	end
	beginUse(character, key)
	local def = Rules.def(key) :: any
	local total = Rules.healing(key, services.Skills.statBonus(player, POTENT_STAT))
	task.delay(def.healAt, heal, player, character, total, def.healSeconds)
end

-- A ground ray for one placement: solid world only, past every body.
local function groundCast(): Placement.Cast
	local params = NpcGround.worldParams(services, nil)
	params.RespectCanCollide = true
	return function(from: Vector3, reach: Vector3): Placement.Hit?
		local result = Workspace:Raycast(from, reach, params)
		if result == nil then
			return nil
		end
		local part = result.Instance
		local anchored = part:IsA("Terrain") or (part:IsA("BasePart") and part.Anchored)
		return { position = result.Position, normal = result.Normal, firm = anchored and result.Material ~= Enum.Material.Water }
	end
end

-- Where the use of `key` would set its pieces down now, or nil and why not.
local function siteFor(character: Model, key: string): (Site?, string?)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end
	if humanoid.SeatPart then
		return nil, "Get down first"
	end
	local cast = groundCast()
	local anchor = Placement.anchor(cast, root.Position, root.CFrame.LookVector, root.Size.Y / 2 + humanoid.HipHeight)
	if anchor == nil then
		return nil, "Stand on level ground"
	end
	local def = Rules.def(key) :: any
	local pieces = Placement.pieces((TestKit.clips :: any)[def.useClip])
	local frames = Placement.frames(cast, anchor, pieces)
	if frames == nil then
		return nil, "No room to set it down here"
	end
	return { anchor = anchor, pieces = pieces, frames = frames }, nil
end

-- Whether the use begun at `startedAt` may still set its piece down.
local function stillPlacing(player: Player, character: Model, key: string, startedAt: number): boolean
	return player.Character == character
		and character:GetAttribute(Rules.TOOL_AT) == startedAt
		and services.DamageChain.livingHumanoid(player) ~= nil
		and not services.StatusEffects.isStunned(player)
		and services.Inventory.carries(player, key) > 0
end

-- Sets the worn `key` down where the player stands (Tables.Tools use "place").
local function place(player: Player, character: Model, key: string)
	local err = useRefusal(player, character, key)
	if err then
		tell(player, err, key)
		return
	end
	local placer = placers[key]
	local site, why = siteFor(character, key)
	if site and placer.refusal then
		why = placer.refusal(site)
	end
	if site == nil or why then
		if why then
			services.UiBridge.toast(player, why, "bad")
		end
		return
	end
	local startedAt = beginUse(character, key)
	task.delay(site.pieces[1].at, function()
		local root = character:FindFirstChild("HumanoidRootPart")
		if stillPlacing(player, character, key, startedAt) and root ~= nil and root:IsA("BasePart") then
			if Placement.inReach(site.anchor, root.Position) then
				placer.setDown(player, site)
				return
			end
			services.UiBridge.toast(player, "Stay put to set it down", "bad")
		end
		endUse(character, startedAt) -- cancelled: the clip stops and the hands are free
	end)
end

function Tools.onPlace(key: string, placer: Placer)
	local def = Rules.def(key)
	assert(def and def.use == "place", `Tools.onPlace: {key} is not a "place" tool (Tables.Tools)`)
	assert(placers[key] == nil, `Tools.onPlace: {key} already has a service`)
	placers[key] = placer
end

-- The review reel's box shapes: a placeholder until it has its own model (ART).
function Tools.buildProp(prop: string, frame: CFrame): Model
	local model = BoxProp.build(prop, (TestKit.props :: any)[prop])
	model:PivotTo(frame)
	return model
end

function Tools.buildPiece(site: Site, index: number): Model
	return Tools.buildProp(site.pieces[index].prop, site.frames[index])
end

function Tools.ownerPrompt(owner: Player, part: BasePart, actionText: string, objectText: string, use: () -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.KeyboardKeyCode = PROMPT_KEY
	prompt.GamepadKeyCode = PROMPT_PAD
	prompt.HoldDuration = PROMPT_HOLD
	prompt.MaxActivationDistance = PROMPT_REACH
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute(Rules.OWNER, owner.UserId)
	CollectionService:AddTag(prompt, Rules.OWNED_PROMPT) -- others' devices hide it (PlacedToolPrompts)
	prompt.Triggered:Connect(function(player: Player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if player ~= owner or services.DamageChain.livingHumanoid(player) == nil then
			return
		end
		if root and root:IsA("BasePart") and (root.Position - part.Position).Magnitude <= PROMPT_REACH + PROMPT_SLACK then
			use()
		end
	end)
	prompt.Parent = part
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
		local key = worn :: string
		local use = (Rules.def(key) :: any).use
		if use == "drink" then
			drink(player, character, key)
		else
			place(player, character, key)
		end
	end
end

local function unwatch(player: Player)
	for _, connection in watches[player] or {} do
		connection:Disconnect()
	end
	watches[player] = nil
end

-- A gun drawn takes the hands: the tool goes away (a drink's clip ends; its heal plays on).
local function follow(player: Player, character: Model)
	unwatch(player)
	local function gunMoved()
		if Rules.held(character) ~= nil and not Rules.handsFree(character) then
			setHeld(character, nil)
		end
	end
	local list = {}
	for _, attribute in Rules.GUN_ATTRIBUTES do
		table.insert(list, character:GetAttributeChangedSignal(attribute):Connect(gunMoved))
	end
	watches[player] = list
end

-- A tool that left the bag and the slot (sold, vaulted, traded) goes away,
-- with whatever it placed.
local function onInventoryChanged(player: Player)
	local held = Tools.inHand(player)
	if held and services.Inventory.carries(player, held) <= 0 then
		Tools.putAway(player)
	end
	for key, placer in placers do
		if services.Inventory.carries(player, key) <= 0 then
			placer.clear(player)
		end
	end
end

local function forget(player: Player)
	unwatch(player)
	heals[player] = nil
	for _, placer in placers do
		placer.clear(player)
	end
end

function Tools.init(registry)
	services = registry
end

function Tools.start()
	for key, def in ToolTable do
		assert(def.use ~= "place" or placers[key], `Tools: no service places {key} (Tools.onPlace)`)
	end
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
