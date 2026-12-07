--!strict
--[[
	Knock: a hit that throws the character back and a little up (the snake
	boss's tail sweep). For Config.Knock.duration seconds the shared push
	carries the character the way it was hit, fading to nothing; for the first
	Config.Knock.rise seconds it also lifts it, then gravity brings it down.
	While knocked the character can't start a dash, roll, slide, crouch or
	Brand. The Brand already under way still wins.

	The server starts a knock from outside the simulation with Knock.give, the
	same way Horses sets the riding attributes; a predicting client gets it
	with the server's state and replays from there. State is in attributes on
	the character, cleared once it is over (in the saddle, where Knock.step
	doesn't run, once the rider is back on foot):
	  KnockAt   time() the knock started
	  KnockVel  the flat push it started with, studs a second

	Knock.step returns the velocity the shared push should hold this frame (or
	nil) and whether the push should hold the vertical axis too.
]]

local Config = require(script.Parent.Config)

local Knock = {}

-- Server only, outside the simulation. `push` is the flat throw (studs a
-- second); its height is ignored, Config.Knock.up sets the lift.
function Knock.give(character: Model, push: Vector3)
	local flat = Vector3.new(push.X, 0, push.Z)
	if flat.Magnitude < 1e-3 then
		return
	end
	character:SetAttribute("KnockVel", flat)
	character:SetAttribute("KnockAt", time())
end

function Knock.isActive(character: Model, now: number): boolean
	local started = character:GetAttribute("KnockAt") :: number?
	return started ~= nil and now - started >= 0 and now - started < Config.Knock.duration
end

function Knock.step(rig: any, now: number): (Vector3?, boolean)
	local character: Model = rig.character
	local started = character:GetAttribute("KnockAt") :: number?
	local push = character:GetAttribute("KnockVel") :: Vector3?
	if started == nil or push == nil then
		return nil, false
	end
	local age = now - started
	local K = Config.Knock
	if age >= K.duration then
		character:SetAttribute("KnockAt", nil)
		character:SetAttribute("KnockVel", nil)
		return nil, false
	end
	if age < 0 then
		return nil, false
	end
	-- Eases out: fast at first, settling as the character lands.
	local left = 1 - age / K.duration
	local velocity = push * (left * left)
	if age < K.rise then
		return velocity + Vector3.new(0, K.up, 0), true
	end
	return velocity, false
end

return Knock
