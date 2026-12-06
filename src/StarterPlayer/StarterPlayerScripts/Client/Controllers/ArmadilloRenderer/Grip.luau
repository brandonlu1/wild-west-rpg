--!strict
--[[
	ArmadilloRenderer.Grip: Ironsides' right paw alive on the cannon (user,
	2026-12-05: "make his claw that holds the cannon be able to move"; chose
	keeping hold but moving on it). Waiting, it shifts its grip now and then,
	along the barrel and round over the top of it, and drums its claws there;
	under it again, it steadies the barrel while the other paw loads,
	squeezes it braced for the shot and clenches as it kicks; it holds on
	hard through a fight and lets its claws fall slack when dazed.

	Where the paw holds is in the cannon's own frame at rest (Look carries
	it by the chest and the cannon's turn in its arm, Cannon.gunFrame); the
	paw is turned with the cannon, round the barrel, and its claws curl
	about the barrel's length.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)
local Arms = require(script.Parent.Arms)
local Cannon = require(script.Parent.Cannon)

local Grip = {}

local MESH = ArmadilloMesh :: any
local S = Armadillo.SCALE
local BARREL = (MESH.cannonAxis :: Vector3).Unit -- along the barrel, toward the muzzle
local MIDDLE = (MESH.rigid.Cannon.at :: Vector3) * S -- on the barrel's line
local OFF_BARREL = (Arms.GRIP - MIDDLE).Unit -- from the barrel out past the paw

local TAP_EVERY = 2.2 -- seconds between bouts of drumming its claws on top of the barrel ...
local TAPS = 3 -- ... this many taps a bout ...
local TAP_RATE = 7 -- ... this many a second ...
local TAP_OPEN = 0.5 -- ... its claws lifted this far off it (radians)
local REGRIP_EVERY = 6.5 -- seconds between shifting its grip, waiting
-- Where it holds, waiting, in turn: studs along the barrel, and radians
-- round it (0 under it, as at rest; OVER_TOP on top, to drum its claws).
local OVER_TOP = -1.3
local SPOTS = { { 0.5, OVER_TOP }, { 0, 0 }, { -0.4, OVER_TOP }, { 0.9, 0 } }
local ROUND = 1.5 -- studs of moving a radian round the barrel counts as
local SLIDE_RATE = 7 -- how quickly the paw moves to a new spot (per second)
local SLIDE_LIFT = 0.8 -- studs the paw comes off the barrel per stud it has still to move ...
local MAX_LIFT = 0.6 -- ... at most
local SLIDE_OPEN = 0.8 -- radians its claws open per stud of lift
local SQUEEZE = 0.3 -- radians its claws tighten holding on hard ...
local CLENCH = 0.45 -- ... and clench as the shot kicks
local BRACE_TREMBLE = 0.06 -- radians its grip trembles braced for the shot
local SLACK = -0.4 -- radians its claws fall open, dazed

local CALM = { idle = true, walk = true, taunt = true }

export type Grip = {
	slide: number, -- studs along the barrel the paw holds (eased) ...
	around: number, -- ... and radians round it
}

function Grip.new(): Grip
	return { slide = 0, around = 0 }
end

-- How the paw holds the cannon in `state` (`cannon`: the cannon move's
-- pose; `slack` 0..1: how dazed): where its wrist is (in the cannon's frame
-- at rest, Look carrying it), how far round the barrel it has gone, and how
-- far its claws curl (radians, + tighter).
function Grip.hold(grip: Grip, state: string, now: number, dt: number, cannon: Cannon.Pose?, slack: number): (Vector3, number, number)
	local curl = 0
	local spot = { grip.slide, 0 } -- holding on to fight: under it, where it is
	if CALM[state] then
		spot = SPOTS[math.floor(now / REGRIP_EVERY) % #SPOTS + 1]
		local into = now % TAP_EVERY
		if grip.around < 0.8 * OVER_TOP and into < TAPS / TAP_RATE then
			curl -= TAP_OPEN * math.sin(math.pi * ((into * TAP_RATE) % 1))
		end
	elseif state == "cannon" and cannon then
		curl += SQUEEZE * math.max(0.6 * cannon.reach, cannon.fuse) + BRACE_TREMBLE * cannon.fuse * math.sin(now * 40) + CLENCH * Cannon.kickShare(cannon)
	elseif state == "dazed" then
		curl += SLACK * slack
	else
		curl += SQUEEZE
	end
	local ease = 1 - math.exp(-SLIDE_RATE * dt)
	grip.slide += (spot[1] - grip.slide) * ease
	grip.around += (spot[2] - grip.around) * ease
	local still = math.abs(spot[1] - grip.slide) + ROUND * math.abs(spot[2] - grip.around)
	local lift = math.min(still * SLIDE_LIFT, MAX_LIFT)
	local round = CFrame.fromAxisAngle(BARREL, grip.around)
	local wrist = MIDDLE + round:VectorToWorldSpace(Arms.GRIP - MIDDLE + OFF_BARREL * lift) + BARREL * grip.slide
	return wrist, grip.around, curl - SLIDE_OPEN * lift
end

-- Lays the right paw on the barrel (`deltas`, as Look's poseFor, after
-- Arms has laid the arm, its forearm turned `fore`): turned with the cannon
-- (`carried`: the chest's move and the cannon's turn in the arm), `around`
-- the barrel, its claws curled `curl` round it.
function Grip.lay(deltas: { [string]: CFrame }, carried: CFrame, fore: CFrame, around: number, curl: number)
	local turned = CFrame.fromAxisAngle(carried:VectorToWorldSpace(BARREL), around + curl) * carried.Rotation
	deltas.PawR = turned * fore.Rotation:Inverse()
end

return Grip
