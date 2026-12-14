--!strict
--[[
	NpcDirector (server)
	Far NPCs are just numbers; it wakes the ones near players.

	Architecture: NPCs move.
	Flow: NpcDirector -> Perception -> Brain -> Navigation -> NpcMovement -> InterestManager
	Network: sends NpcEvents (spawns, deaths and attack warnings; never dropped)

	Brings a creature into play and runs its life: knocked out, gone, back.

	  NpcDirector.spawn(npc, life) -> record?
	      Makes npc.model a fighter (Entities.add), tags it for the devices
	      that draw it, and hands it to its Brain mind. Nil (and the model
	      destroyed) if Entities refused it. Knocked out, it goes:
	        life.knockedOut()          it drops: state "down", its move cleared
	        (untargetable, downFor seconds)
	        life.vanished()            state "gone": off the field
	        (respawnAfter seconds; nil: taken out for good, NpcDirector.remove)
	        life.place()               where it comes back (optional)
	        (health full, targetable again)
	        life.revived()             back in play: state set, ready to think
	      A creature taken out (NpcDirector.remove) part-way stops there.
	  NpcDirector.remove(npc)       out of play for good: record, hitboxes, model, mind;
	                                then life.removed() (optional), for the service's own lists
	  NpcDirector.activeCount()     how many NPCs are awake now (ServerHealth's ActiveNpcs sample).
	                                Every NPC is awake until the wake and sleep radii exist, so
	                                today it counts every living Entities record.

	To build:
	  [ ] Keep every NPC as a plain record (type, position, state) while no player is near
	  [ ] Wake and sleep radii with a gap between them, so NPCs don't flicker on the edge
	  [ ] Spawn zones and enemy levels (the Enemies and spawning system)
	  [ ] Announce spawns and deaths on NpcEvents
]]

local CollectionService = game:GetService("CollectionService")

local Brain = require(script.Parent.Brain)

local NpcDirector = {}

NpcDirector.Needs = { "Entities", "Brain" }

export type Life = {
	mind: any, -- the Brain mind it thinks with
	type: string, -- its NpcTypes key
	maxHealth: number,
	shapes: { any }?, -- its hitboxes (Entities.add)
	tag: string, -- the CollectionService tag its renderer draws
	downFor: number, -- seconds it lies knocked out before it vanishes
	respawnAfter: number?, -- seconds gone before it comes back; nil: never
	knockedOut: () -> (),
	vanished: () -> (),
	place: (() -> ())?,
	revived: () -> (),
	removed: (() -> ())?,
	onHit: ((record: any, zone: string, amount: number, by: Player?) -> ())?,
}

-- What NpcDirector reads and writes on a creature.
type Npc = { model: Model, record: any, state: string }

local services
-- Every creature in play, with its life.
local spawned: { [any]: Life } = {}

-- Brain skips a creature only in an out-of-play state, so a hook that forgets to set one fails here.
local function assertOutOfPlay(npc: Npc, hook: string)
	assert(Brain.outOfPlay(npc.state), `NpcDirector: after {hook} the creature is '{npc.state}', not out of play`)
end

local function runLife(npc: Npc, life: Life, record: any)
	life.knockedOut()
	assertOutOfPlay(npc, "knockedOut")
	services.Entities.setTargetable(record, false)
	task.wait(life.downFor)
	if spawned[npc] == nil then
		return
	end
	life.vanished()
	assertOutOfPlay(npc, "vanished")
	if life.respawnAfter == nil then
		NpcDirector.remove(npc)
		return
	end
	task.wait(life.respawnAfter)
	if spawned[npc] == nil then
		return
	end
	if life.place then
		life.place()
	end
	services.Entities.restore(record)
	services.Entities.setTargetable(record, true)
	life.revived()
end

function NpcDirector.spawn(npc: Npc, life: Life): any
	local record = services.Entities.add(npc.model, {
		type = life.type,
		maxHealth = life.maxHealth,
		shapes = life.shapes,
		onHit = life.onHit,
		onDeath = function(record)
			runLife(npc, life, record)
		end,
	})
	if record == nil then
		npc.model:Destroy()
		return nil
	end
	npc.record = record
	CollectionService:AddTag(npc.model, life.tag)
	spawned[npc] = life
	services.Brain.add(life.mind, npc, life.type)
	return record
end

function NpcDirector.remove(npc: Npc)
	local life = spawned[npc]
	if life == nil then
		return
	end
	spawned[npc] = nil
	services.Brain.remove(life.mind, npc)
	services.Entities.remove(npc.record)
	npc.model:Destroy()
	if life.removed then
		life.removed()
	end
end

function NpcDirector.init(registry)
	services = registry
end

function NpcDirector.activeCount(): number
	return services.Entities.livingCount()
end

function NpcDirector.start() end

return NpcDirector
