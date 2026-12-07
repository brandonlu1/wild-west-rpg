--!strict
--[[
	StatusEffects (server)
	Poison, burning, stun and slow on players and creatures, one system for
	both (design p4). The numbers are in Shared/Tables/StatusEffects and the
	rules in Shared/Combat/Status; this keeps each target's state, runs the
	clock, deals the ticks and shows what is on.

	Flow: a creature (Snakes' strikes poison) or a hold (Canines' latch,
	      Tarantulas' cling) -> StatusEffects -> ticks through
	      DamageChain.hurtPlayer (players) or DamageChain.effectTick (creatures)
	Network: none of its own. A player's effects go to their HUD's
	         "StatusEffects" bit (UiBridge.set, Shared/Screens/Hud); ticks
	         on creatures go out as Results "tick" (DamageChain).

	For other services (target = a Player or an Entities record):
	  StatusEffects.apply(target, kind, options?)      -> whether it landed
	      options = { stacks, duration, by = Player? (who caused it) }
	  StatusEffects.hold(target, kind, holder, speed?)  on until released;
	      holder is any name unique to the cause ("Wolves", "Tarantula12")
	  StatusEffects.release(target, kind, holder)
	  StatusEffects.remove(target, kind)                a cure
	  StatusEffects.isStunned(target), StatusEffects.speedScale(target)

	It sets, on the player's character or the creature's model:
	  SpeedScale  the share of speed kept, nil at full (Movement.Momentum
	              slows players by it)
	  Stunned     true while stunned

	Everything comes off on death, respawn and leaving, and when a creature
	is out of reach (dead, or untargetable like a tarantula underground).
	A ForceField (spawn protection) keeps new effects off; holds still land.
	Players obey Stunned and SpeedScale in Shared.Movement (Stun, Momentum)
	and their guns; creatures through Shared.Util.NpcStatus.

	In Studio only, for testing: setting Workspace's "DevStatus" attribute to
	an effect ("Stun", "Slow", ...) puts it on every creature within
	DEV_REACH studs of a player, and "DevStatusSelf" on every player. Each
	clears itself once applied.

	To build:
	  [ ] Icons, and tick numbers in FeelTuning.numbers.colors (EffectsHud)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Status = require(ReplicatedStorage.Shared.Combat.Status)
local Effects = require(ReplicatedStorage.Shared.Tables.StatusEffects)

local StatusEffects = {}

StatusEffects.Needs = { "DamageChain", "Entities", "UiBridge" }

export type Options = Status.Options & {
	by: Player?, -- who caused it (credit for a creature's ticks)
}

type Entry = {
	player: Player?, -- nil for a creature
	model: Model, -- where SpeedScale and Stunned go
	state: Status.State,
	by: { [string]: Player }, -- by effect: who caused it (credit for its ticks)
	speedScale: number?, -- the SpeedScale attribute as last set
	stunned: boolean?, -- the Stunned attribute as last set
	shown: string, -- the HUD lines last sent, as text ("" = none)
}

local STEP = 0.1 -- seconds between clock steps; a tick lands at most this late
local DEV_REACH = 40 -- studs from a player that Studio's DevStatus reaches creatures
local HUD = "StatusEffects" -- the HUD bit (Shared/Screens/Hud)

local services -- every other service, by name (set in init)
local entries: { [any]: Entry } = {} -- by Player or Entities record
local snapshot: { any } = {} -- the targets one step walks, reused
local sinceStep = 0

local function isPlayer(target: any): boolean
	return typeof(target) == "Instance" and target:IsA("Player")
end

local function check(target: any, kind: string?)
	if not isPlayer(target) and not (type(target) == "table" and typeof(target.model) == "Instance") then
		error("StatusEffects: the target must be a Player or an Entities record", 3)
	end
	if kind ~= nil and Effects[kind] == nil then
		error(`StatusEffects: no status effect '{kind}' (Shared/Tables/StatusEffects)`, 3)
	end
end

-- The model effects can be on: a player's living character, a creature
-- that is alive and targetable.
local function reachableModel(target: any): Model?
	if isPlayer(target) then
		local humanoid = services.DamageChain.livingHumanoid(target)
		return if humanoid then humanoid.Parent :: Model else nil
	end
	if target.alive and target.model.Parent ~= nil then
		return target.model
	end
	return nil
end

local function linesKey(lines: { Status.Line }): string
	local parts = table.create(#lines)
	for i, line in lines do
		parts[i] = `{line.name}x{line.stacks}:{line.seconds or "-"}`
	end
	return table.concat(parts, ",")
end

-- Puts the state where others see it: the attributes, and the HUD when its lines change.
local function show(entry: Entry, now: number)
	local scale = Status.speedScale(entry.state, now)
	local speedScale = if scale < 1 then scale else nil
	if entry.speedScale ~= speedScale then
		entry.speedScale = speedScale
		entry.model:SetAttribute("SpeedScale", speedScale)
	end
	local stunned = if Status.stunned(entry.state, now) then true else nil
	if entry.stunned ~= stunned then
		entry.stunned = stunned
		entry.model:SetAttribute("Stunned", stunned)
	end
	local player = entry.player
	if player then
		local lines = Status.lines(entry.state, now)
		local key = linesKey(lines)
		if key ~= entry.shown then
			entry.shown = key
			services.UiBridge.set(player, HUD, { effects = lines })
		end
	end
end

local function drop(target: any, entry: Entry)
	entries[target] = nil
	Status.clear(entry.state)
	entry.model:SetAttribute("SpeedScale", nil)
	entry.model:SetAttribute("Stunned", nil)
	local player = entry.player
	if player and player.Parent ~= nil and entry.shown ~= "" then
		services.UiBridge.set(player, HUD, { effects = {} })
	end
end

-- Deals one step's ticks: a player's through their armor rules (venom and
-- fire go through it), a creature's as an effect tick.
local function deal(target: any, entry: Entry, ticks: { [string]: number })
	local player = entry.player
	for kind, amount in ticks do
		if player then
			services.DamageChain.hurtPlayer(player, amount, Effects[kind].damageKind)
		else
			services.DamageChain.effectTick(target, kind, amount, entry.by[kind])
		end
	end
end

local function step(dt: number)
	if next(entries) == nil then
		sinceStep = 0
		return
	end
	sinceStep += dt
	if sinceStep < STEP then
		return
	end
	sinceStep = 0
	local now = time()
	-- A snapshot: a tick can kill, and a death handler may touch the effects.
	table.clear(snapshot)
	for target in entries do
		table.insert(snapshot, target)
	end
	for _, target in snapshot do
		local entry = entries[target]
		if entry == nil then
			continue
		end
		if reachableModel(target) ~= entry.model then
			drop(target, entry)
			continue
		end
		local ticks = Status.step(entry.state, now)
		if ticks then
			deal(target, entry, ticks)
		end
		if entries[target] ~= entry then
			continue -- dropped while its ticks landed
		end
		if Status.isIdle(entry.state) then
			drop(target, entry)
		else
			show(entry, now)
		end
	end
end

-- The target's entry on `model` (its reachable model), made if it has none.
local function entryFor(target: any, model: Model): Entry
	local entry = entries[target]
	if entry and entry.model ~= model then
		drop(target, entry) -- from an earlier life
		entry = nil
	end
	if entry == nil then
		entry = {
			player = if isPlayer(target) then target :: Player else nil,
			model = model,
			state = Status.new(),
			by = {},
			shown = "",
		}
		entries[target] = entry
	end
	return entry :: Entry
end

-- Puts `kind` on the target for its timer. Returns whether it landed (not
-- when the target is dead, out of reach, spawn-protected or immune).
function StatusEffects.apply(target: any, kind: string, options: Options?): boolean
	check(target, kind)
	local model = reachableModel(target)
	if model == nil or model:FindFirstChildOfClass("ForceField") then
		return false
	end
	local entry = entryFor(target, model)
	local now = time()
	local wasOn = Status.isOn(entry.state, kind, now)
	if not Status.apply(entry.state, kind, now, options) then
		return false
	end
	local by = options and options.by
	if by or not wasOn then
		entry.by[kind] = by -- a fresh effect forgets who caused the last one
	end
	show(entry, now)
	return true
end

-- Holds `kind` on the target until release(target, kind, holder), leaving
-- `speed` of their speed. Cheap to call every frame.
function StatusEffects.hold(target: any, kind: string, holder: string, speed: number?)
	check(target, kind)
	local model = reachableModel(target)
	if model == nil then
		return
	end
	local entry = entryFor(target, model)
	local now = time()
	if Status.hold(entry.state, kind, holder, now, speed) then
		show(entry, now)
	end
end

function StatusEffects.release(target: any, kind: string, holder: string)
	check(target, kind)
	local entry = entries[target]
	if entry == nil then
		return
	end
	local now = time()
	if Status.release(entry.state, kind, holder, now) then
		show(entry, now)
	end
end

-- Takes `kind` off at once (a cure: the Doctor, a tonic).
function StatusEffects.remove(target: any, kind: string)
	check(target, kind)
	local entry = entries[target]
	local now = time()
	if entry and Status.remove(entry.state, kind, now) then
		show(entry, now)
	end
end

function StatusEffects.isStunned(target: any): boolean
	check(target)
	local entry = entries[target]
	return entry ~= nil and Status.stunned(entry.state, time())
end

-- The share of their speed the target keeps (1 when nothing slows it).
function StatusEffects.speedScale(target: any): number
	check(target)
	local entry = entries[target]
	return if entry then Status.speedScale(entry.state, time()) else 1
end

-- Studio testing: Workspace's DevStatus (creatures near players) or
-- DevStatusSelf (players) names an effect to put on them (see the header).
local function devStatus(attribute: string, onCreatures: boolean)
	local kind = Workspace:GetAttribute(attribute)
	if kind == nil then
		return
	end
	Workspace:SetAttribute(attribute, nil)
	if type(kind) ~= "string" or Effects[kind] == nil then
		warn(`StatusEffects: {attribute} must name an effect in Shared/Tables/StatusEffects, not {tostring(kind)}`)
		return
	end
	local near = {} -- each creature once, however many players are near it
	for _, player in Players:GetPlayers() do
		if not onCreatures then
			StatusEffects.apply(player, kind)
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			for _, record in services.Entities.within(root.Position, DEV_REACH) do
				near[record] = true
			end
		end
	end
	for record in near do
		StatusEffects.apply(record, kind)
	end
end

function StatusEffects.init(registry)
	services = registry
end

function StatusEffects.start()
	RunService.Heartbeat:Connect(step)
	Players.PlayerRemoving:Connect(function(player)
		entries[player] = nil -- leaving: nothing to show or reset
		-- What they put on creatures ticks on, credited to nobody (and the Player not held).
		for _, entry in entries do
			for kind, by in entry.by do
				if by == player then
					entry.by[kind] = nil
				end
			end
		end
	end)
	if RunService:IsStudio() then
		Workspace:GetAttributeChangedSignal("DevStatus"):Connect(function()
			devStatus("DevStatus", true)
		end)
		Workspace:GetAttributeChangedSignal("DevStatusSelf"):Connect(function()
			devStatus("DevStatusSelf", false)
		end)
	end
end

return StatusEffects
