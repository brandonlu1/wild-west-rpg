--!strict
--[[
	Navigation (server)
	Roads use stored paths; off-road requests wait in a queue.

	Architecture: NPCs move.
	Flow: Brain -> Navigation -> NpcMovement

	How a creature gets about its home today: straight-line walks (homes are
	open ground), kept inside the home circle by the caller's own clamp.

	  Navigation.walk(npc, goal, speed?)   walk to `goal` at `speed` (nil: the speed it
	                                       has; a creature that sets it each frame)
	  Navigation.stop(npc)                 stand where it is
	  Navigation.wanderGoal(npc, radius, arrive, rng) -> Vector3
	      npc.goal, or a new random spot within `radius` of its home centre
	      once it is within `arrive` studs of the old one (or has none)
	  Navigation.turn(npc, want, rate, dt) turn toward `want` (flat) at `rate`
	                                       radians a second (Shared.Util.NpcTurn)
	  Navigation.heading(npc)              the flat way it is walking, or zero
	  Navigation.lined(npc, going) -> number?
	      how well it faces the way it is going: 1 straight on, -1 away;
	      nil if it isn't going anywhere (turn-then-go: callers slow the walk
	      while this is low, so it doesn't slide sideways)

	To build:
	  [ ] A road graph with stored paths between towns, stations and camps
	  [ ] Off-road requests go through PathfindingService from a queue, a few each frame
	  [ ] Cache recent paths by start and goal
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NpcGround = require(ReplicatedStorage.Shared.Util.NpcGround)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)

local Navigation = {}

Navigation.Needs = {}

type Npc = {
	root: BasePart,
	humanoid: Humanoid,
	home: { centre: Vector3 },
	goal: Vector3?,
}

local MOVING = 1e-3 -- a flat vector shorter than this is no direction

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function Navigation.walk(npc: Npc, goal: Vector3, speed: number?)
	if speed then
		npc.humanoid.WalkSpeed = speed
	end
	npc.humanoid:MoveTo(goal)
end

function Navigation.stop(npc: Npc)
	npc.humanoid:MoveTo(npc.root.Position)
end

function Navigation.wanderGoal(npc: Npc, radius: number, arrive: number, rng: Random): Vector3
	local goal = npc.goal
	if goal == nil or flat(goal - npc.root.Position).Magnitude < arrive then
		goal = NpcGround.randomInCircle(npc.home.centre, radius, rng)
		npc.goal = goal
	end
	return goal :: Vector3
end

function Navigation.turn(npc: Npc, want: Vector3?, rate: number, dt: number)
	-- (through a constraint: writing root.CFrame stops a Humanoid walking
	-- under server authority, see Shared.Util.NpcTurn)
	NpcTurn.toward(npc.root, want, rate, dt)
end

function Navigation.heading(npc: Npc): Vector3
	return NpcTurn.heading(npc.humanoid, npc.root)
end

function Navigation.lined(npc: Npc, going: Vector3): number?
	local facing = flat(npc.root.CFrame.LookVector)
	if facing.Magnitude <= MOVING or going.Magnitude <= MOVING then
		return nil
	end
	return facing.Unit:Dot(going.Unit)
end

function Navigation.init(_registry) end

function Navigation.start() end

return Navigation
