--!strict
--[[
	Brain (server)
	Thinks 5 to 10 times a second; states come from each monster type's table.

	Architecture: NPCs move.
	Flow: Perception -> Brain -> Navigation

	Runs every creature that has a mind. A creature service defines its mind
	once, named as its NpcTypes `brain`, and adds each body:

	  local mind = services.Brain.define("canine", {
	      think = think,          -- (npc, now): choose what to do; NpcTypes thinkRate times a second
	      frame = frame,          -- (npc, now, dt): carry it out, every frame
	      interrupt = interrupt,  -- (npc, now): a stun lands: stop the move under way
	      before = nil,           -- (now, dt): world the mind keeps up (puddles), before its creatures
	      after = nil,            -- (now, dt): the same, after them (thrown boulders in flight)
	  })
	  npc.nextThink = services.Brain.firstThink(npcType, now, roll)  -- staggered, so a pack doesn't think on one frame
	  services.Brain.add(mind, npc, npcType)  (NpcDirector.spawn does this)
	  services.Brain.remove(mind, npc)     (NpcDirector.remove does this)

	Each mind runs on its own Heartbeat connection (an error in one kind of
	creature stops only that kind, as when each service had its own loop).
	Each frame: `before`, then each body
	that is in play (not "down" or "gone", model still parented): status
	effects (Shared.Util.NpcStatus: a stun holds it and interrupts once as it
	lands), think when due, frame, the walk speed scaled by any slow; then
	`after`. Bodies run in the order added.

	To build:
	  [ ] Far NPCs think less (Scheduler), once NpcDirector puts them to sleep
	  [ ] Actions: shoot (WeaponService fires NPC guns), take cover
	  [ ] Attack warnings go out on NpcEvents so players can react
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)

local Brain = {}

Brain.Needs = {}

-- What Brain reads and writes on a creature; each service's own Npc type has these and more.
export type Body = {
	model: Model,
	root: BasePart,
	humanoid: Humanoid,
	state: string,
	nextThink: number,
	status: NpcStatus.State,
}

export type Definition = {
	think: (npc: any, now: number) -> (),
	frame: (npc: any, now: number, dt: number) -> (),
	interrupt: (npc: any, now: number) -> (),
	before: ((now: number, dt: number) -> ())?,
	after: ((now: number, dt: number) -> ())?,
}

export type Mind = {
	name: string,
	definition: Definition,
	-- Replaced, not edited, when a body leaves: a frame part-way through the old list finishes it.
	bodies: { Body },
	thinkEvery: { [Body]: number },
}

-- Knocked out or between death and respawn: no thinking, no moving.
local OUT_OF_PLAY = { down = true, gone = true }

local mindNames: { [string]: true } = {}

local function clock(): number
	return Workspace:GetServerTimeNow()
end

-- Seconds between thinks for a type, from its NpcTypes row.
local function thinkInterval(npcType: string): number
	local row = NpcTypes[npcType]
	assert(row, `Brain: no NpcTypes row '{npcType}'`)
	assert(row.thinkRate > 0, `Brain: NpcTypes '{npcType}' doesn't think (thinkRate 0)`)
	return 1 / row.thinkRate
end

-- A state in which a creature is out of play (knocked out, or gone until it respawns).
function Brain.outOfPlay(state: string): boolean
	return OUT_OF_PLAY[state] == true
end

local function stepMind(mind: Mind, dt: number)
	local now = clock()
	local definition = mind.definition
	local think, frame, interrupt = definition.think, definition.frame, definition.interrupt
	local thinkEvery = mind.thinkEvery
	if definition.before then
		definition.before(now, dt)
	end
	for _, npc in mind.bodies do
		local interval = thinkEvery[npc]
		if interval == nil or OUT_OF_PLAY[npc.state] or npc.model.Parent == nil then
			continue -- removed this frame, out of play, or its model taken away
		end
		local stunned, landed = NpcStatus.step(npc.status, npc.model, npc.root)
		if landed then
			interrupt(npc, now)
		end
		if not stunned then
			if now >= npc.nextThink then
				npc.nextThink = now + interval
				think(npc, now)
			end
			frame(npc, now, dt)
		end
		NpcStatus.scaleWalk(npc.status, npc.model, npc.humanoid)
	end
	if definition.after then
		definition.after(now, dt)
	end
end

function Brain.define(name: string, definition: Definition): Mind
	assert(not mindNames[name], `Brain: a mind named '{name}' is defined twice`)
	mindNames[name] = true
	local mind: Mind = { name = name, definition = definition, bodies = {}, thinkEvery = {} }
	RunService.Heartbeat:Connect(function(dt)
		stepMind(mind, dt)
	end)
	return mind
end

-- When a new body first thinks: somewhere in its first think interval.
function Brain.firstThink(npcType: string, now: number, rng: Random): number
	return now + rng:NextNumber(0, thinkInterval(npcType))
end

function Brain.add(mind: Mind, npc: Body, npcType: string)
	local row = NpcTypes[npcType]
	assert(row and row.brain == mind.name, `Brain: '{npcType}' runs brain '{row and row.brain}', not '{mind.name}'`)
	assert(mind.thinkEvery[npc] == nil, "Brain: this body is in its mind already")
	mind.thinkEvery[npc] = thinkInterval(npcType)
	local bodies = table.clone(mind.bodies)
	table.insert(bodies, npc)
	mind.bodies = bodies
end

function Brain.remove(mind: Mind, npc: Body)
	if mind.thinkEvery[npc] == nil then
		return
	end
	mind.thinkEvery[npc] = nil
	local bodies = table.clone(mind.bodies)
	table.remove(bodies, table.find(bodies, npc) :: number)
	mind.bodies = bodies
end

function Brain.init(_registry) end

function Brain.start() end

return Brain
