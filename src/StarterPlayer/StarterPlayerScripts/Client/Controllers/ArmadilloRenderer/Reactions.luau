--!strict
--[[
	ArmadilloRenderer.Reactions: what makes Ironsides look alive between and
	under its moves (user, 2026-12-04: "make the boss feel like a real living
	thing instead of a robot"): it flinches when shot, reels dazed on its
	feet after smashing into the posts, shakes its head clear, and stumbles
	a step from the cannon's kick.

	Turns about the joints in the model's axes, added on top of Look's
	poseFor (+X tips a hanging limb forward and a body back).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local Ease = require(script.Parent.Ease)

local Reactions = {}

local smoothstep = Ease.smoothstep

local FLINCH = 0.35 -- seconds a flinch takes to settle
local FLINCH_ATTACK = 0.05 -- seconds to its sharpest
Reactions.FLINCH_GAP = 0.2 -- seconds before another hit can flinch it again
local REEL_RATE = 5 -- radians a second its dazed sway goes round
local SHAKE_RATE = 24 -- radians a second its head shakes from side to side

export type Add = (name: string, turn: CFrame) -> ()

local function rot(x: number, y: number, z: number): CFrame
	return CFrame.Angles(x, y, z)
end

-- How hard it is flinching, `since` seconds after a hit of `power` (1: a shot in the flesh).
function Reactions.flinch(since: number, power: number): number
	if since < 0 or since >= FLINCH then
		return 0
	end
	local share = if since < FLINCH_ATTACK then since / FLINCH_ATTACK else 1 - smoothstep((since - FLINCH_ATTACK) / (FLINCH - FLINCH_ATTACK))
	return share * power
end

-- Its reactions `t` seconds into `state`, flinching `flinch` hard: turns
-- through `add`, and the body's offset.
function Reactions.pose(add: Add, state: string, t: number, now: number, flinch: number): CFrame
	local body = CFrame.identity
	if flinch > 0 then
		-- Head snapped back, a twitch through the neck and shoulders.
		add("Head", rot(0.35 * flinch, 0.15 * flinch * math.sin(now * 40), 0))
		add("Neck", rot(0.12 * flinch, 0, 0))
		add("Jaw", rot(-0.35 * flinch, 0, 0)) -- a snarl
		add("Torso", rot(0.06 * flinch, 0, 0))
		body *= CFrame.new(0, 0, 0.3 * flinch)
	end

	local reel = Armadillo.dazedReel(state, t)
	if reel > 0 then
		-- Reeling: the body sways round in circles, head lolling, arms
		-- hanging loose, feet stumbling.
		local w = now * REEL_RATE
		add("Torso", rot(0.14 * math.sin(w) * reel, 0, 0.18 * math.cos(w) * reel))
		add("Neck", rot(-0.2 * reel, 0, 0))
		add("Head", rot((-0.15 + 0.12 * math.sin(w * 1.3)) * reel, 0.35 * math.sin(w * 0.7) * reel, 0.25 * math.cos(w * 1.1) * reel))
		add("UpperArmL", rot((-0.25 + 0.2 * math.sin(w + 1)) * reel, 0, 0.2 * reel))
		add("ThighL", rot(0.25 * math.sin(w * 0.8) * reel, 0, 0))
		add("ThighR", rot(-0.25 * math.sin(w * 0.8) * reel, 0, 0))
		body *= CFrame.new(0, -0.5 * reel, 0)
	end

	local sit = Armadillo.sitShare(state, t)
	if sit > 0 then
		-- Down on its rump: leaning back on it, legs splayed out ahead, an arm propping it up.
		local D = Armadillo.DAZED
		add("Hips", rot(0.7 * sit, 0, 0))
		add("Spine", rot(-0.15 * sit, 0, 0))
		add("Chest", rot(-0.1 * sit, 0, 0))
		add("ThighL", rot(1.25 * sit, -0.4 * sit, 0))
		add("ThighR", rot(1.25 * sit, 0.4 * sit, 0))
		add("ShinL", rot(-0.3 * sit, 0, 0))
		add("ShinR", rot(-0.3 * sit, 0, 0))
		add("UpperArmL", rot(-0.5 * sit, 0, 0.5 * sit))
		add("Tail1", rot(-0.3 * sit, 0, 0))
		body *= CFrame.new(0, -D.drop * sit, D.back * sit)
	end

	local shake = Armadillo.headShake(state, t)
	if shake > 0 then
		-- Back on its feet: a hard shake of the head to clear it.
		local s = math.sin(now * SHAKE_RATE)
		add("Head", rot(0.05 * math.sin(now * 30) * shake, 0.55 * s * shake, 0.2 * math.sin(now * SHAKE_RATE + 1) * shake))
		add("Neck", rot(0, 0.2 * s * shake, 0))
		add("Torso", rot(0, 0.06 * s * shake, 0.04 * math.sin(now * SHAKE_RATE / 2) * shake))
	end
	return body
end

-- The cannon's kick: a step back to catch itself (`share` of the kick, 0..1).
function Reactions.stumble(add: Add, share: number)
	if share <= 0 then
		return
	end
	add("ThighR", rot(-0.35 * share, 0, 0))
	add("ShinR", rot(-0.25 * share, 0, 0))
	add("ThighL", rot(0.12 * share, 0, 0))
end

return Reactions
