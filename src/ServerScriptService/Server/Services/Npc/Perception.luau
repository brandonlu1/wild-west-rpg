--!strict
--[[
	Perception (server)
	Sight lines, gunshots heard; picks a target.

	Architecture: NPCs move.
	Flow: NpcDirector -> Perception -> Brain; NpcMovement feeds it positions

	What a creature notices, from its home (npc.home, a Home):

	  Perception.look(npc, from?) -> (Player?, BasePart?)
	      The player it chases now, stored in npc.target, and their living
	      root: the nearest within home.aggro of `from` (default its root)
	      and inside home.leash of home.centre; the current one counts as
	      closer, so a near tie doesn't flip the chase (Shared.Util.NpcTargets).
	  Perception.healIfCalm(npc, now, calmFor)
	      Full health again once it has had no fight (npc.calmSince, which the
	      creature sets while it fights) for calmFor seconds.

	To build:
	  [ ] Sight checks as budgeted raycasts (Scheduler), for awake NPCs only
	  [ ] Hear gunshots: WeaponService reports each shot's position and loudness
	  [ ] Last attacker first, before the nearest
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NpcTargets = require(ReplicatedStorage.Shared.Util.NpcTargets)

local Perception = {}

Perception.Needs = { "Entities" }

-- Where a creature lives and how far it chases (Navigation keeps it inside too).
export type Home = {
	centre: Vector3, -- on the ground
	radius: number, -- it wanders within this
	leash: number, -- it lets go of a player further than this from the centre
	aggro: number?, -- it notices a player this close; no limit if nil
}

type Npc = {
	root: BasePart,
	home: Home,
	target: Player?,
	calmSince: number,
	record: any,
}

local services

function Perception.look(npc: Npc, from: Vector3?): (Player?, BasePart?)
	local home = npc.home
	local target = NpcTargets.nearest({
		from = from or npc.root.Position,
		current = npc.target,
		leashCentre = home.centre,
		leashRadius = home.leash,
		aggro = home.aggro,
	})
	npc.target = target
	return target, if target then NpcTargets.livingRoot(target) else nil
end

function Perception.healIfCalm(npc: Npc, now: number, calmFor: number)
	local record = npc.record
	if now - npc.calmSince > calmFor and record.health < record.maxHealth then
		services.Entities.heal(record)
	end
end

function Perception.init(registry)
	services = registry
end

function Perception.start() end

return Perception
