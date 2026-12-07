--!strict
--[[
	NpcStatus: how a creature AI obeys the status effects on its model. The
	server's StatusEffects sets "Stunned" and "SpeedScale" (the share of speed
	kept; a stun keeps none) there; every creature's Heartbeat loop does:

	  local stunned, landed = NpcStatus.step(npc.status, model, root)
	  if landed then interrupt(npc, now) end   -- the AI's own: end the move under way (and its push)
	  if not stunned then think / frame as before end
	  NpcStatus.scaleWalk(npc.status, model, humanoid)   -- while it walks or is stunned

	A move that sets its own WalkSpeed (a charge, a driven roll) skips
	scaleWalk while it runs: special moves keep their speed.

	  Stunned  no think and no frame (no new moves, no hits), held still
	  Slowed   the walk speed the AI asks for is scaled after its frame, and
	           its attack cooldowns stretch (cooldown): it attacks less often.
	           Special moves (pounces, leaps, charges) keep their speed, so
	           their client timelines (StateAt) stay in step.
]]

local NpcStatus = {}

export type State = {
	stunned: boolean,
	walkIntent: number?, -- the walk speed the AI last asked for
	walkSet: number?, -- the speed last written here, as the Humanoid stores it
}

function NpcStatus.new(): State
	return { stunned = false, walkIntent = nil, walkSet = nil }
end

function NpcStatus.isStunned(model: Model): boolean
	return model:GetAttribute("Stunned") == true
end

-- The share of its speed the creature keeps: 1 at full, 0 while stunned.
function NpcStatus.speedScale(model: Model): number
	local scale = model:GetAttribute("SpeedScale")
	return if type(scale) == "number" then math.clamp(scale, 0, 1) else 1
end

-- An attack cooldown, stretched while slowed.
function NpcStatus.cooldown(model: Model, seconds: number): number
	local scale = NpcStatus.speedScale(model)
	return if scale > 0 then seconds / scale else seconds
end

-- Before the AI's think and frame. Returns whether it is stunned (skip
-- both) and whether the stun landed this frame (interrupt the move under way).
function NpcStatus.step(state: State, model: Model, root: BasePart?): (boolean, boolean)
	local stunned = NpcStatus.isStunned(model)
	local landed = stunned and not state.stunned
	state.stunned = stunned
	if stunned then
		if root and not root.Anchored then
			local v = root.AssemblyLinearVelocity
			if v.X ~= 0 or v.Z ~= 0 then
				root.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
			end
		end
	end
	return stunned, landed
end

-- After the AI's frame: the walk speed it asked for, times the share kept.
-- A new value from the AI (anything but what was written here) is its new ask.
function NpcStatus.scaleWalk(state: State, model: Model, humanoid: Humanoid)
	local current = humanoid.WalkSpeed
	if current ~= state.walkSet then
		state.walkIntent = current
	end
	local want = (state.walkIntent :: number) * NpcStatus.speedScale(model)
	if current ~= want then
		humanoid.WalkSpeed = want
		state.walkSet = humanoid.WalkSpeed -- read back: the Humanoid stores it as a float
	else
		state.walkSet = current
	end
end

return NpcStatus
