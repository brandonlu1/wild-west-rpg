--!strict
--[[
	ArmadilloRenderer.Reactions: what makes Ironsides look alive between and
	under its moves (user, 2026-12-04: "make the boss feel like a real living
	thing instead of a robot"): it flinches when shot, reels dazed on its
	feet after smashing into the posts (its weight lurching about, the feet
	stumbling after it), drops onto its rump, and shakes its head clear.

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
local LURCH_RATE = 4 -- radians a second its weight lurches about as it reels ...
local LURCH = 1.4 -- ... studs out (its feet stumble after it)
local SHAKE_RATE = 24 -- radians a second its head shakes from side to side
local ARMS_OUT = 1.2 -- radians its arms are thrown out to the sides, dazed (off the ground) ...
local ARMS_WAVE = 0.15 -- ... waving for balance
local SIT_SINK = 1.3 -- studs it bounces down as its rump hits the sand (Ease.bounce) ...
local SIT_JOLT = 0.35 -- ... radians its head snaps down with it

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
-- through `add`, the body's offset, and where its weight has lurched to
-- (studs in the ground's frame: its feet stumble after it), if it has.
function Reactions.pose(add: Add, state: string, t: number, now: number, flinch: number): (CFrame, Vector3?)
	local body = CFrame.identity
	local lurch: Vector3? = nil
	if flinch > 0 then
		-- Head snapped back, a twitch through the neck and shoulders.
		add("Head", rot(0.35 * flinch, 0.15 * flinch * math.sin(now * 40), 0))
		add("Neck", rot(0.12 * flinch, 0, 0))
		add("Jaw", rot(-0.35 * flinch, 0, 0)) -- a snarl
		add("Torso", rot(0.06 * flinch, 0, 0))
		body *= CFrame.new(0, 0, 0.3 * flinch)
	end

	local reel = Armadillo.dazedReel(state, t)
	local sit = Armadillo.sitShare(state, t)
	if reel > 0 then
		-- Reeling: the body sways round in circles, head lolling; on its
		-- feet, its weight lurches about.
		local w = now * REEL_RATE
		add("Torso", rot(0.14 * math.sin(w) * reel, 0, 0.18 * math.cos(w) * reel))
		add("Neck", rot(-0.2 * reel, 0, 0))
		add("Head", rot((-0.15 + 0.12 * math.sin(w * 1.3)) * reel, 0.35 * math.sin(w * 0.7) * reel, 0.25 * math.cos(w * 1.1) * reel))
		local l = now * LURCH_RATE
		local off = Vector3.new(LURCH * math.sin(l), 0, 0.8 * LURCH * math.cos(l * 0.7)) * reel * (1 - sit)
		lurch = off
		body *= CFrame.new(off.X, -0.5 * reel, off.Z)
	end

	local out = math.max(reel, sit)
	if out > 0 then
		-- Dazed, reeling or sat down, its arms are thrown out to the sides
		-- waving for balance, clear of the sand (user, 2026-12-05: "have his
		-- arms OUT while he is dizzy, so they don't clip through the
		-- ground"). The right one only shows bare-handed: holding the
		-- cannon, it holds it out (Look).
		local wave = math.sin(now * 2.3)
		add("UpperArmL", rot((0.25 + ARMS_WAVE * wave) * out, 0, (-ARMS_OUT + ARMS_WAVE * math.cos(now * 1.9)) * out))
		add("ForearmL", rot(0.35 * out, 0, 0))
		add("UpperArmR", rot((0.25 - ARMS_WAVE * wave) * out, 0, (ARMS_OUT - ARMS_WAVE * math.cos(now * 1.7)) * out))
		add("ForearmR", rot(0.35 * out, 0, 0))
	end

	if sit > 0 then
		-- Down on the back of its shell: leaning back, legs stuck out flat
		-- in front, toes up, the tail lying out behind. Tipping the hips
		-- back already swings the legs forward, so the thighs turn only a
		-- little more.
		local D = Armadillo.DAZED
		add("Hips", rot(0.6 * sit, 0, 0))
		add("Spine", rot(-0.1 * sit, 0, 0))
		add("Chest", rot(-0.1 * sit, 0, 0))
		add("ThighL", rot(0.25 * sit, -0.35 * sit, 0))
		add("ThighR", rot(0.25 * sit, 0.35 * sit, 0))
		add("ShinL", rot(1.2 * sit, 0, 0))
		add("ShinR", rot(1.2 * sit, 0, 0))
		add("FootL", rot(-0.4 * sit, 0, 0))
		add("FootR", rot(-0.4 * sit, 0, 0))
		add("Tail1", rot(-0.6 * sit, 0, 0))
		-- The thud: the whole body jolts down into the sand and settles, the head snapping down.
		local thud = Ease.bounce(t - (D.open + D.reel + D.sit))
		add("Chest", rot(-0.3 * SIT_JOLT * thud, 0, 0))
		add("Neck", rot(-SIT_JOLT * thud, 0, 0))
		body *= CFrame.new(0, -D.drop * sit - SIT_SINK * thud, D.back * sit)
	end

	local shake = Armadillo.headShake(state, t)
	if shake > 0 then
		-- Back on its feet: a hard shake of the head to clear it.
		local s = math.sin(now * SHAKE_RATE)
		add("Head", rot(0.05 * math.sin(now * 30) * shake, 0.55 * s * shake, 0.2 * math.sin(now * SHAKE_RATE + 1) * shake))
		add("Neck", rot(0, 0.2 * s * shake, 0))
		add("Torso", rot(0, 0.06 * s * shake, 0.04 * math.sin(now * SHAKE_RATE / 2) * shake))
	end
	return body, lurch
end

return Reactions
