--!strict
--[[
	Armadillo: Ironsides, the third boss (user, 2026-12-04: "a giant
	armadillo monster. it will have a really hard shell ... a rolling charge,
	and jump pound (in ball, like a cannon ball), maybe it holds a cannon?
	and it will also have a defensive curl"). A reared, hunched starsteel
	beast in a battered hat and spiked boots, a fort's cannon clamped under
	its right arm (tools/monsters/armadillo.py).

	Shared by the server (Server Npc/Armadillo: what hits) and devices
	(Client ArmadilloRenderer: what it looks like). Positions are in the BASE
	frame: the ground under the root, facing where the root faces (-Z ahead,
	+X its right), at game size (Tables.ArmadilloMesh is at scale 1, drawn
	SCALE times bigger).

	States (`State`; `StateAt` = workspace:GetServerTimeNow() when it began):
	  idle     stands in its arena facing the way players come, smoking
	  taunt    a player came in: rears back and roars
	  walk     closes in on its target between moves
	  swipe    a sweep of its claws at whoever is close in front (a fan)
	  cannon   loads a ball by hand (off the bandolier, down the muzzle,
	           punched home), levels the cannon onto its target and lobs it:
	           Shot{i} = where each lands, ShotAt{i} = when it was fired
	  roll     curls into the ball, revs in place and rolls at its target,
	           steering after them and bouncing off the rim (Bounces,
	           BounceAt); the last rim it hits flips it over
	  dizzy    out of the ball after a roll, reeling round in a slow circle,
	           seeing stars, until it topples onto its back
	  flipped  on its back, belly up, legs kicking: the opening; then it
	           rolls back onto its feet and shakes its head clear
	  pound    curled, it leaps onto its target and slams down: PoundAt (the
	           circle), PoundFrom, Hop (which leap), HopAt (its takeoff)
	  curl     curled tight against fire, then springs open with a shockwave
	  stagger  a crystal broke and it reels out of whatever it was doing
	  uncurl   opens back out of the ball
	  down     knocked out; gone: away until it respawns

	Armour (armorOf): the shell turns most of a shot, the face, belly and
	limbs don't; on its back its belly takes double. The starsteel crystals
	on its shell are weak points (as the design doc's bosses): each breaks
	after CRYSTAL.health of damage (CrystalBroken{i}), staggers it, and
	cracks the shell a little more for the rest of that fight.

	Made for a group of three, like Old Rattlebarrel (GROUP).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)

local Armadillo = {}

local MESH = ArmadilloMesh :: any

Armadillo.TAG = "Armadillo"
Armadillo.NPC_TYPE = "Armadillo" -- its row in Tables.NpcTypes
Armadillo.SCALE = 1 -- the Blender body is drawn this many times bigger

local S = Armadillo.SCALE

Armadillo.HULL = Vector3.new(8, 6, 8)
Armadillo.HIP_HEIGHT = 0.2
Armadillo.ROOT_Y = Armadillo.HIP_HEIGHT + Armadillo.HULL.Y / 2 -- the root's height above the ground
Armadillo.HEIGHT = MESH.height * S -- the top of its hat, standing
Armadillo.BAR_HEIGHT = Armadillo.HEIGHT + 2 - Armadillo.ROOT_Y -- the overhead bar's anchor above the root
Armadillo.BALL_RADIUS = MESH.ballRadius * S
-- The ball sits on the ground right under the root (the renderer centres
-- the mesh's ball there), so the server can roll the root.
Armadillo.BALL_CENTRE = Vector3.new(0, Armadillo.BALL_RADIUS, 0)

-- Temporary sand, 600 studs straight ahead of the spawn: flat ground clear
-- of the other bosses (user, 2026-12-04: "its okay to keep a temporary
-- arena for it for now").
Armadillo.ARENA = {
	offset = Vector3.new(0, 0, -600), -- the middle, in the SpawnLocation's frame
	radius = 56, -- the sand; the posts stand round it
	aggro = 50, -- a living player this close to the middle wakes it
	leash = 80, -- it lets go of a player this far out
	calm = 8, -- seconds with nobody to fight before it heals and goes back
	respawn = 60, -- seconds gone after it is knocked out
	downFor = 3,
}
-- The ball's middle stays this far from the arena's middle: there it hits the posts.
Armadillo.RIM = Armadillo.ARENA.radius - Armadillo.BALL_RADIUS

Armadillo.TAUNT = { duration = 2.4 }

Armadillo.WALK = {
	close = 18, -- studs off its target it stops
	slack = 6, -- it sets off again once they are this much further
	speed = 11, -- studs a second (a player walks at 6 and sprints at 18)
	speedEnraged = 14,
	hurry = 17, -- when its target is hurryFrom or further off
	hurryFrom = 34,
	turn = 2.6, -- radians a second
	turnFast = 5,
	gap = { 0.9, 1.6 }, -- seconds between moves
	gapEnraged = { 0.4, 0.9 },
}

Armadillo.SWIPE = {
	range = 12, -- studs: a target this close and in front draws a swipe
	reach = 14,
	arc = math.rad(150),
	windup = 0.7, -- the fan shows; it stops turning at `lock`
	lock = 0.5,
	hit = 0.85,
	done = 1.5,
	damage = 24,
	throw = 45, -- studs a second, flat (Movement.Knock)
}

-- A muzzle-loader: each shot is loaded by hand (user, 2026-12-04: "make an
-- animation for the boss loading the cannon with a cannon ball, and then
-- another one of it firing"): a ball off the bandolier, the muzzle tipped
-- up, the ball dropped in and punched down; then it levels the cannon onto
-- its target with the fuse fizzing, braces, and fires.
Armadillo.CANNON = {
	load = 1.5, -- seconds loading each ball
	loadQuick = 0.9, -- the same in a hurry, for the enraged volley
	aim = 0.7, -- then levelling it onto its target, the fuse fizzing, until it fires
	lock = 0.3, -- the circle stops following its target this long before each shot
	shots = 1,
	shotsEnraged = 3,
	flight = 1.2, -- seconds in the air
	radius = 9,
	damage = 30,
	throw = 55,
	after = 0.9, -- seconds after the last shot before it moves again
	minRange = 14, -- studs: closer than this it never picks the cannon
	recoil = 1.6, -- studs the body kicks back as each shot fires (drawn, on top of `knock`)
	knock = 2.5, -- studs each shot shoves it back along the ground
	knockTime = 0.25, -- seconds the shove takes
}
Armadillo.MAX_SHOTS = Armadillo.CANNON.shotsEnraged

Armadillo.ROLL = {
	curl = 0.55, -- into the ball
	rev = 0.85, -- spinning in place, aimed (the strip warns)
	lock = 0.25, -- it stops turning this long before it goes
	speed = 44,
	speedEnraged = 52,
	accel = 0.45, -- seconds to full speed
	steer = 0.8, -- radians a second after its target while they are ahead
	steerEnraged = 1.25,
	ahead = 0.2, -- cos: further round than this and it stops steering
	rush = 4.5, -- seconds at most before it skids to a stop
	skid = 0.7,
	bounces = 1, -- rims it bounces off before the one that flips it
	bouncesEnraged = 2,
	damage = 30,
	throw = 75,
	minRange = 16,
}

-- Every roll ends with it dizzy (user, 2026-12-04: "after rolling he gets
-- super dizzy, and spins a little before falling down, and then shakes his
-- head and starts fighting again"): it reels round, topples onto its back
-- (FLIP: the belly's opening), gets up and shakes its head.
Armadillo.DIZZY = {
	duration = 1.7, -- seconds reeling before it topples
	open = 0.35, -- popping out of the ball as it starts
	spin = 1.8, -- radians a second it turns as it reels
}

Armadillo.FLIP = {
	duration = 4.3, -- toppling, on its back, getting up and shaking its head
	fall = 0.4, -- tipping over onto its back
	right = 0.7, -- rolling back onto its feet ...
	shake = 0.7, -- ... then shaking its head clear, on its feet
	tip = math.rad(18), -- past flat on its back, so the belly faces a little forward
}

Armadillo.POUND = {
	curl = 0.5,
	aim = 0.55, -- crouched on the ground, the circle following its target ...
	flight = 1.0, -- ... then the leap; the circle locks at takeoff
	peak = 24, -- studs at the top of the arc
	radius = 13,
	damage = 34,
	throw = 60,
	hops = 1,
	hopsEnraged = 3,
	rest = 0.9, -- curled after the last landing
	minRange = 8,
}

Armadillo.CURL = {
	tuck = 0.45,
	hold = 3.2,
	open = 0.45, -- springing open, the shockwave going out
	warn = 1.0, -- the burst's circle shows this long before it
	radius = 15,
	damage = 20,
	throw = 55,
	trigger = 0.07, -- share of its most health taken within `window` seconds that makes it curl
	window = 3,
	crowd = 2, -- or this many players within crowdRange
	crowdRange = 12,
	cooldown = 14,
}

Armadillo.UNCURL = { duration = 0.6 }
Armadillo.STAGGER = { duration = 1.4 }

-- Shares of a shot's damage it takes, by hitbox (armorOf).
Armadillo.ARMOR = {
	shell = 0.1,
	perCrystal = 0.05, -- more for each crystal broken this fight
	curled = 0.5, -- times the shell's, while curled up against fire
	belly = 1,
	flippedBelly = 2,
	head = 1, -- (the gun's headshot bonus still applies)
	limb = 0.75,
	tail = 0.4,
	crystal = 1.5,
}

Armadillo.CRYSTAL = {
	health = 0.035, -- share of its most health each crystal takes before it breaks
}

Armadillo.ENRAGED = 0.5 -- share of its health left when it gets angrier

Armadillo.GROUP = {
	health = { 0.6, 0.8, 1.0, 1.2 }, -- shares of NpcTypes' health for 1, 2, 3 and 4 players ...
	more = 0.15, -- ... and this much more for each past that
}

function Armadillo.healthShare(players: number): number
	local g = Armadillo.GROUP
	players = math.max(players, 1)
	if players <= #g.health then
		return g.health[players]
	end
	return g.health[#g.health] + (players - #g.health) * g.more
end

-- Timings ---------------------------------------------------------------------------

local C = Armadillo.CANNON
local R = Armadillo.ROLL
local F = Armadillo.FLIP
local P = Armadillo.POUND
local CU = Armadillo.CURL

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function Armadillo.shots(enraged: boolean): number
	return if enraged then C.shotsEnraged else C.shots
end

-- Seconds loading each ball, in a move of `count` shots (a volley loads quicker).
function Armadillo.loadTime(count: number): number
	return if count > 1 then C.loadQuick else C.load
end

-- Seconds each shot takes, loading and aiming.
function Armadillo.shotCycle(count: number): number
	return Armadillo.loadTime(count) + C.aim
end

-- Seconds into the cannon move that loading shot `i` begins, and that it leaves the muzzle.
function Armadillo.loadAt(i: number, count: number): number
	return (i - 1) * Armadillo.shotCycle(count)
end

function Armadillo.shotFire(i: number, count: number): number
	return i * Armadillo.shotCycle(count)
end

function Armadillo.cannonDone(count: number): number
	return Armadillo.shotFire(count, count) + C.after
end

function Armadillo.hops(enraged: boolean): number
	return if enraged then P.hopsEnraged else P.hops
end

-- Seconds into the pound that leap `k` leaves the ground, and lands.
function Armadillo.hopTakeoff(k: number): number
	return P.curl + (k - 1) * (P.aim + P.flight) + P.aim
end

function Armadillo.hopLand(k: number): number
	return Armadillo.hopTakeoff(k) + P.flight
end

function Armadillo.poundDone(hops: number): number
	return Armadillo.hopLand(hops) + P.rest
end

-- The leap that is under way (or about to be) `t` seconds into the pound.
function Armadillo.hopAt(t: number): number
	return math.max(1, math.floor((t - P.curl) / (P.aim + P.flight)) + 1)
end

function Armadillo.curlBurst(): number
	return CU.tuck + CU.hold
end

function Armadillo.curlDone(): number
	return Armadillo.curlBurst() + CU.open
end

function Armadillo.rollGo(): number
	return R.curl + R.rev
end

-- How far into the ball it is (0 standing, 1 a ball), `t` seconds into `state`.
function Armadillo.ballShare(state: string, t: number): number
	if state == "roll" then
		return smoothstep(t / R.curl)
	elseif state == "pound" then
		return smoothstep(t / P.curl)
	elseif state == "curl" then
		if t < CU.tuck then
			return smoothstep(t / CU.tuck)
		end
		return 1 - smoothstep((t - Armadillo.curlBurst()) / CU.open)
	elseif state == "uncurl" then
		return 1 - smoothstep(t / Armadillo.UNCURL.duration)
	elseif state == "dizzy" then
		return 1 - smoothstep(t / Armadillo.DIZZY.open)
	end
	return 0
end

function Armadillo.isBall(state: string, t: number): boolean
	return Armadillo.ballShare(state, t) >= 0.5
end

-- How far onto its back it is (0 on its feet, 1 on its back).
function Armadillo.flipShare(state: string, t: number): number
	if state ~= "flipped" then
		return 0
	end
	if t < F.fall then
		return smoothstep(t / F.fall)
	end
	local shakeFrom = F.duration - F.shake
	local rightFrom = shakeFrom - F.right
	if t >= shakeFrom then
		return 0
	elseif t > rightFrom then
		return 1 - smoothstep((t - rightFrom) / F.right)
	end
	return 1
end

-- 0..1 how hard it is shaking its head clear, at the end of being flipped.
function Armadillo.headShake(state: string, t: number): number
	if state ~= "flipped" then
		return 0
	end
	local into = t - (F.duration - F.shake)
	return if into > 0 then 1 - into / F.shake else 0
end

-- A lobbed flight from `from` to `to`, `u` (0..1) of the way, `peak` studs over the straight line.
function Armadillo.lob(from: Vector3, to: Vector3, u: number, peak: number): Vector3
	return from:Lerp(to, u) + Vector3.new(0, 4 * peak * u * (1 - u), 0)
end

-- A cannonball's arc rises higher the further it goes.
function Armadillo.shotPeak(from: Vector3, to: Vector3): number
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z).Magnitude
	return math.max(6, flat * 0.3)
end

-- The ball tumbles forward once over each leap (base frame, about its middle).
function Armadillo.poundSpin(t: number): CFrame
	local k = Armadillo.hopAt(t)
	local u = math.clamp((t - Armadillo.hopTakeoff(k)) / P.flight, 0, 1)
	return CFrame.Angles(-2 * math.pi * smoothstep(u), 0, 0)
end

-- Armour ------------------------------------------------------------------------------

export type Form = {
	ball: boolean,
	flipped: boolean,
	curled: boolean, -- curled up against fire (the curl move, before it springs open)
}

function Armadillo.formOf(state: string, t: number): Form
	return {
		ball = Armadillo.isBall(state, t),
		flipped = Armadillo.flipShare(state, t) >= 0.5,
		curled = state == "curl" and t < Armadillo.curlBurst(),
	}
end

-- The share of a hit's damage it takes on hitbox `zone`.
function Armadillo.armorOf(zone: string, form: Form, broken: number): number
	local A = Armadillo.ARMOR
	if string.sub(zone, 1, 7) == "Crystal" then
		return A.crystal
	elseif zone == "Shell" then
		local share = A.shell + A.perCrystal * broken
		return if form.curled then share * A.curled else share
	elseif zone == "Belly" then
		return if form.flipped then A.flippedBelly else A.belly
	elseif zone == "Head" then
		return A.head
	elseif zone == "Tail" then
		return A.tail
	end
	return A.limb
end

-- Hitboxes ----------------------------------------------------------------------------

export type Box = { name: string, size: Vector3, offset: CFrame, round: boolean, live: boolean }

local BODY_BOXES = { "Shell", "Belly", "Head", "ArmL", "ArmR", "LegL", "LegR", "Tail" }
-- The soft parts and crystals sit partly inside the shell's box: a shot that
-- meets the shell's box still finds them just behind it (Entities weakPointAlong).
local WEAK = { Belly = true, Head = true }
local ROOT_TO_BASE = CFrame.new(0, -Armadillo.ROOT_Y, 0)
local TUCKED = Vector3.new(0.5, 0.5, 0.5) -- a box that isn't live, out of the way in the ball's middle

local function scaled(frame: CFrame): CFrame
	return CFrame.new(frame.Position * S) * frame.Rotation
end

Armadillo.CRYSTALS = #MESH.crystals

local crystalStand: { Vector3 } = {}
local crystalBall: { Vector3 } = {} -- from the ball's middle, curled as the mesh
for i, crystal in MESH.crystals do
	crystalStand[i] = (crystal.stand :: Vector3) * S
	crystalBall[i] = ((crystal.ball :: Vector3) - (MESH.ballCentre :: Vector3)) * S
end

local function crystalSize(i: number): Vector3
	return Vector3.one * (MESH.crystals[i].radius * 2 * S)
end

-- On its back: turned about its side so the shell's back faces the ground,
-- tipped FLIP.tip further so the belly faces ahead (the server turns it to
-- face the sand's middle), about the shell's middle, then lifted to rest on it.
local function flipFrame(): CFrame
	local shell = MESH.hitboxes.Shell
	local box = scaled(shell.cframe)
	local up = box.UpVector -- out of its back
	local angle = math.pi - math.atan2(up.Z, up.Y) - F.tip
	local turned = CFrame.new(box.Position) * CFrame.Angles(angle, 0, 0) * CFrame.new(-box.Position)
	local placed = turned * box
	local half = (shell.size :: Vector3) * S / 2
	local lowest = placed.Position.Y
		- math.max(
			math.abs(placed.RightVector.Y) * half.X,
			math.abs(placed.UpVector.Y) * half.Y,
			math.abs(placed.LookVector.Y) * half.Z
		)
	return CFrame.new(0, -lowest, 0) * turned
end

Armadillo.FLIP_FRAME = flipFrame() -- base frame -> where the standing body lies on its back

-- Entities order, standing: the body's boxes, then Crystal1.. (for Entities.add).
Armadillo.HITBOXES = {} :: { { name: string, size: Vector3, offset: CFrame, weak: boolean } }
for _, name in BODY_BOXES do
	local box = MESH.hitboxes[name]
	table.insert(Armadillo.HITBOXES, { name = name, size = (box.size :: Vector3) * S, offset = ROOT_TO_BASE * scaled(box.cframe), weak = WEAK[name] == true })
end
for i = 1, Armadillo.CRYSTALS do
	table.insert(Armadillo.HITBOXES, { name = "Crystal" .. i, size = crystalSize(i), offset = ROOT_TO_BASE * CFrame.new(crystalStand[i]), weak = true })
end

-- Where each hitbox is (from the root), in HITBOXES order. `spin`: how the
-- ball is turned about its middle (nil: rolling too fast to aim at, so its
-- crystals can't be hit); `broken[i]`: crystal i is gone.
function Armadillo.boxes(form: Form, spin: CFrame?, broken: { boolean }): { Box }
	local list: { Box } = {}
	local ballMiddle = ROOT_TO_BASE * CFrame.new(Armadillo.BALL_CENTRE)
	local lying = if form.flipped then Armadillo.FLIP_FRAME else CFrame.identity
	for _, name in BODY_BOXES do
		local box = MESH.hitboxes[name]
		if form.ball then
			if name == "Shell" then
				table.insert(list, { name = name, size = Vector3.one * (Armadillo.BALL_RADIUS * 2), offset = ballMiddle, round = true, live = true })
			else
				table.insert(list, { name = name, size = TUCKED, offset = ballMiddle, round = false, live = false })
			end
		else
			table.insert(list, { name = name, size = (box.size :: Vector3) * S, offset = ROOT_TO_BASE * lying * scaled(box.cframe), round = false, live = true })
		end
	end
	for i = 1, Armadillo.CRYSTALS do
		local name = "Crystal" .. i
		local whole = not broken[i]
		if form.ball then
			local offset = if spin then ballMiddle * CFrame.new(spin:VectorToWorldSpace(crystalBall[i])) else ballMiddle
			table.insert(list, { name = name, size = crystalSize(i), offset = offset, round = false, live = whole and spin ~= nil })
		else
			-- On its back the crystals are under it, against the ground.
			table.insert(list, { name = name, size = crystalSize(i), offset = ROOT_TO_BASE * lying * CFrame.new(crystalStand[i]), round = false, live = whole and not form.flipped })
		end
	end
	return list
end

-- The ball's crystals' middles from the ball's middle, curled as the mesh (for drawing).
function Armadillo.crystalInBall(i: number): Vector3
	return crystalBall[i]
end

return Armadillo
