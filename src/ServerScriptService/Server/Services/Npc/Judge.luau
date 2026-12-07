--[[
	Judge (server)
	The Judge, the second boss fight (user, 2026-12-02: "lets start working
	on his move set", then "when you are done with his boss fight and the
	moves and the cut scene, put him into the game so i can play test").

	One giant at a water hole on his home's pad (Shared.Tables.WorldMap
	Homes.Judge; its numbers are Shared.Monsters.Judge ARENA), and a sealed
	hall far below it (HALL) for the second half. What he does and when is
	in Shared.Monsters.Judge; think() picks, THINK seconds apart, frame()
	runs the timings every Heartbeat.

	His body is a real Roblox R6 rig (Players:CreateHumanoidModelFromDescription)
	scaled SCALE times, dressed in the Blender pieces (MonsterArt.judge,
	placed by Shared.Tables.JudgeMesh) once they have loaded, with his props
	(rifle, ledger, fiddle and bow, pistol) welded to his hands and shown per
	move. Its leg blocks and its plain head are hidden under the pieces. The
	server plays his clips (Shared.Tables.JudgeArt) on its Animator, which
	every device sees; his face is the head's TextureID. Hits on him go to
	fixed hitboxes (Entities shapes, Judge.HITBOXES), never his body parts.

	Hits on players go through DamageChain.hurtPlayer (armor; a ForceField blocks them)
	and throws go through Movement.Knock (the leash's yank too), except his
	bullets (the rifle, the quick-draw, the wager), which are real projectiles
	(Server Projectiles) that rocks and pillars stop.

	Status effects (Shared.Util.NpcStatus): stunned, he holds still and the
	move under way ends (a leap drops where it is, no more of its hits land);
	slowed, he walks slower and his moves come further apart (each move
	keeps its own speed). The change-over
	between the halves runs on: he is untargetable then, so effects drop.

	Fight v3 (2026-12-03): cover and distance stop being safe. Hidden from
	him, he walks round the rock to see you (flankGoal) and picks the moves
	that go over or through it; far off he runs (ROAM.run, the Run clip); the
	leap and the leash's leap land beside a rock, past it, not short of it
	(landingFor); the chase bursts rocks in its way (smashAhead).

	Fight v4 (2026-12-03): harder, his health unchanged. The rifle is out of
	his moves; the quick-draw fans the hammer (fanVictim: each shot at the
	next player he can see). A player standing on him between moves sets off
	the stomp (STOMP, think). He goes after whoever is hurting him (THREAT:
	the record's onHit fills npc.hurtBy, pickTarget weighs it).

	Between the halves everyone in the fight is moved into the hall behind a
	black screen with Movement.Warp (a server-side PivotTo of a player does not
	move a predicting client under Server Authority), after the server has
	asked Roblox to stream the hall to them.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local Boulder = require(ReplicatedStorage.Shared.Monsters.Boulder)
local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local JudgeArt = require(ReplicatedStorage.Shared.Tables.JudgeArt)
local JudgeMesh = require(ReplicatedStorage.Shared.Tables.JudgeMesh)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)
local NpcOwnership = require(ReplicatedStorage.Shared.Util.NpcOwnership)
local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)

local Fight = {}

Fight.Needs = { "Entities", "PlayerHitboxes", "Projectiles", "DamageChain" }

local ARENA = Judge.ARENA
local HALL = Judge.HALL
local ROAM = Judge.ROAM
local R = Judge.RIFLE
local L = Judge.LEDGER
local H = Judge.HEELS
local ST = Judge.STARSTEEL
local D = Judge.DANCE
local W = Judge.WITNESS
local WG = Judge.WAGER
local FALL = Judge.FALL
local BEATEN = Judge.BEATEN
local LP = Judge.LEAP
local RO = Judge.ROAR
local QD = Judge.QUICKDRAW
local N = Judge.LEASH
local CH = Judge.CHASE
local SP = Judge.STOMP
local TH = Judge.THREAT
local S = Judge.SCALE

local THINK = 1 / 8
local TURN_RATE = 2.4 -- radians a second, walking
local TURN_FAST = 5
local TAUNT_GAP = 0.4 -- seconds after the taunt before his first move
local TURN_AIM = 2.0 -- following the target down the rifle
local AIM_SEND = 1 / 12
local WIPE = 6 -- seconds with nobody alive in the hall before the fight resets
local ART_WAIT = 20 -- seconds to wait for his meshes before building him plain
local HOME = "Judge" -- the water hole's home in WorldMap.Homes
-- Ground rays start this far above the point: under the hall's ceiling
-- (HALL.height), so in the hall they find its floor, not its roof ...
local GROUND_CAST_ABOVE = 40
-- ... and reach this far down: never to the hall's roof from the water hole.
local GROUND_CAST_DEPTH = 200
local SKIN = Color3.fromRGB(235, 232, 232) -- the faces' own skin (judge_face.py)

type Cover = {
	model: Model,
	at: Vector3,
	name: string,
	parts: { [BasePart]: { number } }, -- transparency, collide, query
	goneUntil: number,
	shard: boolean,
	expires: number?,
	seed: number,
	radius: number,
}

type Npc = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	animator: Animator,
	record: any,
	head: BasePart?, -- the custom head (its TextureID is the face)
	phase: number,
	state: string,
	stateAt: number,
	target: Player?,
	nextThink: number,
	nextMove: number,
	lastMove: string?,
	calmSince: number,
	emptySince: number?,
	enraged: boolean,
	hit: { [Player]: boolean },
	circle: number,
	-- the move under way
	aimAt: Vector3?,
	aimSentAt: number,
	shots: number,
	rock: Cover?,
	markAt: Vector3?,
	snapped: boolean,
	grabDir: Vector3?,
	lunging: boolean,
	thrown: boolean,
	rings: number,
	accused: Player?,
	lanes: { { from: Vector3, to: Vector3 } },
	flipHealth: number,
	drawn: number,
	fighters: { Player },
	moved: boolean,
	generation: number, -- counts resets: a respawn timer from an older fight does nothing
	tracks: { [string]: AnimationTrack },
	playing: { [string]: boolean },
	props: { [string]: { BasePart } },
	face: string?,
	-- fight v2
	outfit: { { BasePart } }, -- [1] the first half's clothes, [2] the hall's bare look (JudgeMesh outfit)
	push: LinearVelocity, -- carries him across in the leap
	leapTo: Vector3?,
	leaping: boolean,
	landed: boolean,
	roarPending: boolean,
	roared: boolean,
	stepAt: number, -- the last MoveTo of a move that walks (the dance's jig, the quick-draw's stride)
	moveEnraged: boolean, -- enraged as the move began: its shot and ring counts (devices were told those)
	-- fight v3
	heading: Vector3?, -- the chase: the way he is running (turns at CHASE.turn)
	running: boolean,
	caught: boolean, -- the chase has its target
	stopAt: number?, -- seconds into the chase its run ended
	lassoTo: Vector3?, -- the leash: where the noose falls
	lassoBlocked: boolean, -- a pillar caught it
	lassoLanded: boolean,
	leashed: Player?, -- who the noose caught
	hurtBy: { { player: Player, amount: number, at: number } }, -- recent hits on him (THREAT)
	stompReady: number, -- clock time the stomp can go again
	crowdedSince: number?, -- since when someone has stood on him between moves (STOMP.dwell)
	fanFor: number, -- the quick-draw shot fanRoot was picked for
	fanRoot: BasePart?, -- who that shot goes at
	status: NpcStatus.State, -- how it obeys a stun or slow
}

type Flight = { from: Vector3, to: Vector3, leaves: number, lands: number, seed: number }
-- `p`: the ring's numbers (Judge.DANCE or Judge.LEAP.wave)
type Ring = { origin: Vector3, at: number, resolved: { [Player]: boolean }, p: any }

local services
local folder: Folder
local hallModel: Model
local centre = Vector3.zero -- the water hole's middle, on the ground
local hallCentre = Vector3.zero
local entrance = Vector3.new(0, 0, 1) -- the home's approach: the way players come from
local boss: Npc? = nil
local covers: { Cover } = {}
local flights: { Flight } = {}
local rings: { Ring } = {}
local roll = Random.new()

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function between(range: { number }): number
	return roll:NextNumber(range[1], range[2])
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function middle(npc: Npc): Vector3
	return if npc.phase == 2 then hallCentre else centre
end

local function leash(npc: Npc): number
	return if npc.phase == 2 then HALL.leash else ARENA.leash
end

local function groundAt(point: Vector3): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies()
	for _, item in services.PlayerHitboxes.characters() do
		table.insert(skip, item)
	end
	for _, name in { "Hitboxes", "PlayerHitboxes" } do
		local item = Workspace:FindFirstChild(name)
		if item then
			table.insert(skip, item)
		end
	end
	if folder then
		-- The arena's rocks and props are not ground; the hall's floor and stage are.
		for _, child in folder:GetChildren() do
			if child ~= hallModel then
				table.insert(skip, child)
			end
		end
	end
	params.FilterDescendantsInstances = skip
	local result = Workspace:Raycast(point + Vector3.new(0, GROUND_CAST_ABOVE, 0), Vector3.new(0, -GROUND_CAST_DEPTH, 0), params)
	if result then
		return result.Position.Y
	end
	-- Nothing under it: the floor of whichever half it is nearer.
	return if math.abs(point.Y - hallCentre.Y) < math.abs(point.Y - centre.Y) then hallCentre.Y else centre.Y
end

local function inCircle(point: Vector3, around: Vector3, radius: number): Vector3
	local offset = flat(point - around)
	if offset.Magnitude <= radius then
		return point
	end
	local pulled = around + offset.Unit * radius
	return Vector3.new(pulled.X, point.Y, pulled.Z)
end

-- Inside the hall's floor, `margin` studs from the walls.
local function inHall(point: Vector3, margin: number): Vector3
	local o = point - hallCentre
	return Vector3.new(
		hallCentre.X + math.clamp(o.X, -HALL.width / 2 + margin, HALL.width / 2 - margin),
		point.Y,
		hallCentre.Z + math.clamp(o.Z, -HALL.length / 2 + margin, HALL.length / 2 - margin)
	)
end

local function keepIn(npc: Npc, point: Vector3, margin: number): Vector3
	if npc.phase == 2 then
		return inHall(point, margin)
	end
	return inCircle(point, centre, ARENA.radius - margin)
end

-- Players ----------------------------------------------------------------------

local function livingRoot(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end
	return root, humanoid
end

-- A blow on a player, through their armor (DamageChain).
local function hurt(player: Player, amount: number)
	services.DamageChain.hurtPlayer(player, amount)
end

local function knock(player: Player, push: Vector3)
	local character = player.Character
	if character and character:FindFirstChildOfClass("ForceField") == nil then
		Movement.Knock.give(character, push)
	end
end

-- How high a player's root is over the floor it stands on (jumping clears rings).
local function rootLift(root: BasePart, floorY: number): number
	local character = root.Parent
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local standing = if humanoid then humanoid.HipHeight + root.Size.Y / 2 else 3
	return root.Position.Y - floorY - standing
end

local function playersNear(point: Vector3, radius: number): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root then
			local offset = root.Position - point
			if flat(offset).Magnitude <= radius and offset.Y > -4 and offset.Y < 9 then
				table.insert(list, player)
			end
		end
	end
	return list
end

-- Living players within `within` of `around`.
local function playersIn(around: Vector3, within: number): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root and flat(root.Position - around).Magnitude <= within and math.abs(root.Position.Y - around.Y) < 60 then
			table.insert(list, player)
		end
	end
	return list
end

local function pickTarget(npc: Npc, within: number): Player?
	-- Who hurt him lately (THREAT): each point of damage counts as studs closer.
	local now = clock()
	local hurt: { [Player]: number } = {}
	local kept = {}
	for _, entry in npc.hurtBy do
		if now - entry.at <= TH.window then
			table.insert(kept, entry)
			hurt[entry.player] = (hurt[entry.player] or 0) + entry.amount
		end
	end
	npc.hurtBy = kept
	local best, bestDistance = nil, math.huge
	for _, player in playersIn(middle(npc), within) do
		local root = livingRoot(player) :: BasePart
		local distance = flat(root.Position - npc.root.Position).Magnitude
		if player == npc.target then
			distance = distance * 0.7 - TH.stick
		end
		distance -= math.min((hurt[player] or 0) * TH.studsPerDamage, TH.most)
		if distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
end

-- Cover ------------------------------------------------------------------------

local function coverParts(model: Model): { [BasePart]: { number } }
	local parts = {}
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") then
			parts[item] = { item.Transparency, if item.CanCollide then 1 else 0, if item.CanQuery then 1 else 0 }
		end
	end
	return parts
end

local SHARD_COLOUR = Color3.fromRGB(46, 48, 60)

-- The Blender boulder on a rock built before it loaded (Shared Boulder).
-- Only while the rock is up: Boulder.dress drops parts that don't collide,
-- and a burst rock's blocks don't. Then the show/hide snapshot is taken again.
local function dressCover(cover: Cover)
	if cover.model:FindFirstChild("Look") or cover.model:GetAttribute("Gone") == true then
		return
	end
	if Boulder.dress(cover.model, cover.seed, cover.radius) then
		local look = cover.model:FindFirstChild("Look")
		if cover.shard and look and look:IsA("BasePart") then
			look.Color = SHARD_COLOUR
			look.Material = Enum.Material.Slate
		end
		cover.parts = coverParts(cover.model)
	end
end

local function showCover(cover: Cover, shown: boolean)
	for part, was in cover.parts do
		if part.Parent then
			part.Transparency = if shown then was[1] else 1
			part.CanCollide = shown and was[2] == 1
			part.CanQuery = shown and was[3] == 1
		end
	end
	cover.model:SetAttribute("Gone", not shown)
	cover.model:SetAttribute("BackAt", if shown then clock() else nil)
	if shown then
		dressCover(cover)
	end
end

local function addCover(name: string, at: Vector3, seed: number, radius: number, shard: boolean): Cover
	local model = Boulder.build(seed, true, radius)
	model.Name = name
	if shard then
		-- Starsteel: dark and heavy, with pale veins (devices add the glow).
		for _, item in model:GetDescendants() do
			if item:IsA("BasePart") then
				item.Color = SHARD_COLOUR
				item.Material = Enum.Material.Slate
			end
		end
		model:SetAttribute("Starsteel", true)
	end
	model:PivotTo(CFrame.new(at) * CFrame.Angles(0, roll:NextNumber(0, math.pi * 2), 0))
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") then
			item.Anchored = true
		end
	end
	model:SetAttribute("JudgeCover", true)
	model.Parent = folder
	local cover: Cover = {
		model = model,
		at = at,
		name = name,
		parts = coverParts(model),
		goneUntil = 0,
		shard = shard,
		expires = nil,
		seed = seed,
		radius = radius,
	}
	table.insert(covers, cover)
	return cover
end

local function coverModels(): { Instance }
	local list = {}
	for _, cover in covers do
		if cover.goneUntil <= clock() then
			table.insert(list, cover.model)
		end
	end
	if hallModel then
		local pillars = hallModel:FindFirstChild("Pillars")
		if pillars then
			table.insert(list, pillars)
		end
	end
	return list
end

-- The cover standing between `from` and `to`, if any.
local function coverBetween(from: Vector3, to: Vector3): Cover?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = coverModels()
	local result = Workspace:Raycast(from, to - from, params)
	if result == nil then
		return nil
	end
	for _, cover in covers do
		if result.Instance:IsDescendantOf(cover.model) then
			return cover
		end
	end
	return nil
end

local function blocked(from: Vector3, to: Vector3): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = coverModels()
	return Workspace:Raycast(from, to - from, params) ~= nil
end

-- Rocks come back; starsteel shards crumble away.
local function tendCover(now: number)
	for i = #covers, 1, -1 do
		local cover = covers[i]
		if cover.expires and now >= cover.expires then
			cover.model:Destroy()
			table.remove(covers, i)
		elseif cover.goneUntil > 0 and now >= cover.goneUntil then
			cover.goneUntil = 0
			if cover.shard then
				cover.model:Destroy()
				table.remove(covers, i)
			else
				showCover(cover, true)
			end
		end
	end
end

-- Body and props --------------------------------------------------------------------

local function eye(npc: Npc): Vector3
	return npc.root.CFrame:PointToWorldSpace(Judge.EYE)
end

local function track(npc: Npc, name: string): AnimationTrack?
	local existing = npc.tracks[name]
	if existing then
		return existing
	end
	local id = JudgeArt.clips[name]
	if id == nil or id == 0 then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = "rbxassetid://" .. id
	local ok, loaded = pcall(function()
		return npc.animator:LoadAnimation(animation)
	end)
	if not ok then
		warn("[Judge] clip " .. name .. " did not load: " .. tostring(loaded))
		return nil
	end
	npc.tracks[name] = loaded
	return loaded
end

local LOOPED = { Idle = true, Walk = true, Run = true, Ledger = true, Fiddle = true, Jig = true, Lasso = true }
local HELD = { -- hold their last pose until stopped
	RifleAim = true, Heave = true, Kneel = true, Point = true, GrabReach = true, Draw = true, Bow = true,
	FiddlePoint = true, LedgerSnap = true, Flip = true, LeapCrouch = true, LeapAir = true,
	PistolAim = true, LassoThrow = true, Yank = true,
}
local BASE = { Idle = true, Walk = true, Run = true } -- baseClips' own: playOnly leaves them be

-- Plays the move clips in `names` and stops every other move clip.
local function playOnly(npc: Npc, names: { string })
	local want = {}
	for _, name in names do
		want[name] = true
	end
	for name, on in npc.playing do
		if on and not want[name] and not BASE[name] then
			local t = npc.tracks[name]
			if t then
				t:Stop(0.25)
			end
			npc.playing[name] = false
		end
	end
	for _, name in names do
		if not npc.playing[name] then
			local t = track(npc, name)
			if t then
				t.Looped = LOOPED[name] == true
				t.Priority = Enum.AnimationPriority.Action
				t:Play(0.2)
				if HELD[name] then
					-- Hold the last pose: stop just before the end. A clip's Length
					-- is 0 until it has downloaded, so wait for it first.
					local track = t
					local started = os.clock()
					task.spawn(function()
						while track.Length <= 0 and os.clock() - started < 5 do
							task.wait()
						end
						local left = track.Length - 0.05 - (os.clock() - started)
						if left > 0 then
							task.wait(left)
						end
						if npc.playing[name] and track.IsPlaying and track.Length > 0 then
							track:AdjustSpeed(0)
						end
					end)
				end
			end
			npc.playing[name] = true
		end
	end
end

local function playOnce(npc: Npc, name: string)
	local t = track(npc, name)
	if t then
		t.Looped = false
		t.Priority = Enum.AnimationPriority.Action2
		t:Play(0.1)
	end
end

-- The idle, and the walk or the run underneath, by how fast he is going.
local function stride(clip: AnimationTrack?, on: boolean, rate: number)
	if clip == nil then
		return
	end
	if on then
		if not clip.IsPlaying then
			clip.Looped = true
			clip.Priority = Enum.AnimationPriority.Movement
			clip:Play(0.25)
		end
		clip:AdjustSpeed(rate)
	elseif clip.IsPlaying then
		clip:Stop(0.25)
	end
end

local function baseClips(npc: Npc)
	local idle = track(npc, "Idle")
	if idle and not idle.IsPlaying then
		idle.Looped = true
		idle.Priority = Enum.AnimationPriority.Idle
		idle:Play(0.3)
	end
	-- His own stride: the feet keep pace with the ground.
	local speed = flat(npc.root.AssemblyLinearVelocity).Magnitude
	local run = track(npc, "Run")
	local running = run ~= nil and speed >= Judge.RUN_FROM
	stride(track(npc, "Walk"), speed > 1.5 and not running, math.clamp(speed / Judge.WALK_STRIDE, 0.3, 2.2))
	stride(run, running, math.clamp(speed / Judge.RUN_STRIDE, 0.6, 2.0))
end

local function showProp(npc: Npc, name: string, shown: boolean)
	local parts = npc.props[name]
	if parts == nil then
		return
	end
	for _, part in parts do
		part.Transparency = if shown then (part:GetAttribute("Shown") :: number? or 0) else 1
	end
end

local PROP_STATES = {
	RifleHand = { rifle = true },
	LedgerHand = { ledger = true },
	Pistol = { wager = true },
}
-- In the hall the fiddle and bow are put away for these (his hands are busy, or he is gone).
local PUT_AWAY = { wager = true, quickdraw = true, leash = true, chase = true, gone = true, fade = true }

local function setProps(npc: Npc)
	local state = npc.state
	local inHand = state == "rifle"
	showProp(npc, "RifleHand", inHand)
	showProp(npc, "RifleBack", npc.phase == 1 and not inHand and state ~= "gone")
	showProp(npc, "LedgerHand", PROP_STATES.LedgerHand[state] == true)
	local fiddling = (npc.phase == 2 or state == "cutscene") and not PUT_AWAY[state]
	showProp(npc, "Fiddle", fiddling)
	showProp(npc, "Bow", fiddling)
	showProp(npc, "Pistol", (state == "wager" and npc.drawn > 0) or state == "quickdraw")
end

local function setFace(npc: Npc)
	local head = npc.head
	if head == nil then
		return
	end
	local face = Judge.faceFor(npc.state)
	if face == npc.face then
		return
	end
	local id = JudgeArt.faces[face]
	if id and id ~= 0 then
		(head :: any).TextureID = "rbxassetid://" .. id
		npc.face = face
	end
end

-- States ---------------------------------------------------------------------------

local CLIPS = {
	taunt = { "Taunt" },
	rifle = { "RifleAim" },
	ledger = { "Ledger" },
	heels = { "GrabReach" },
	starsteel = { "Heave" },
	dance = { "Fiddle", "Jig" }, -- fiddling and dancing at once (the book's last dance)
	witness = { "Point" },
	wager = { "Flip" },
	stagger = { "Stagger" },
	fallen = { "Kneel" },
	curtain = { "Kneel" },
	cutscene = { "Fiddle", "Jig" },
	beaten = { "Bow" },
	leap = { "LeapCrouch" },
	roar = { "Roar" },
	quickdraw = { "PistolAim" },
	stomp = { "Stomp" }, -- the knee hauled up, the foot slammed down at STOMP.windup (land() keeps it playing)
	leash = { "Lasso" },
	chase = { "Point" }, -- he points them out; the run itself is baseClips' Run
}

local function setState(npc: Npc, state: string, now: number)
	npc.state = state
	npc.stateAt = now
	npc.hit = {}
	npc.model:SetAttribute("State", state)
	npc.model:SetAttribute("StateAt", now)
	if npc.leaping then
		-- Cut off mid-leap (beaten or stunned in the air): nothing carries him on.
		npc.push.Enabled = false
		npc.leaping = false
	end
	if state ~= "roam" then
		npc.humanoid:MoveTo(npc.root.Position)
	end
	playOnly(npc, CLIPS[state] or {})
	setProps(npc)
	setFace(npc)
end

local function endMove(npc: Npc, now: number)
	npc.nextMove = now + NpcStatus.cooldown(npc.model, between(if npc.enraged then ROAM.gapEnraged else ROAM.gap))
	npc.humanoid.WalkSpeed = ROAM.speed
	setState(npc, "roam", now)
end

local function clearMoveAttributes(model: Model)
	for _, name in {
		"AimAt", "LockAt", "LedgerRock", "LedgerAt", "GrabFrom", "GrabTo", "ThrowFrom", "ThrowTo", "ThrowAt",
		"ThrowSeed", "RingFrom", "RingCount", "Accused", "CoinFrom", "WagerLost", "Fired", "LeapTo", "LeapAt",
		"Hunted", "LassoTo", "LassoFrom", "LassoAt", "Leashed", "LeashAt", "Smashed", "SmashAt", "StompAt",
	} do
		model:SetAttribute(name, nil)
	end
	for i = 1, math.max(Judge.DANCE.beatsEnraged, W.shades) do
		model:SetAttribute("RingAt" .. i, nil)
		model:SetAttribute("RingFrom" .. i, nil)
		model:SetAttribute("LaneFrom" .. i, nil)
		model:SetAttribute("LaneTo" .. i, nil)
	end
end

local function sendAim(npc: Npc, now: number)
	local aim = npc.aimAt
	if aim and now - npc.aimSentAt >= AIM_SEND then
		npc.aimSentAt = now
		npc.model:SetAttribute("AimAt", aim)
	end
end

-- The hall's pillars, for the raycasts that only they stop (they reach the ceiling).
local function pillarParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local pillars = hallModel and hallModel:FindFirstChild("Pillars")
	params.FilterDescendantsInstances = if pillars then { pillars } else {}
	return params
end

-- Out of every standing rock: pushed off its middle, so he lands beside it
-- (on whichever side `point` was; LEAP.clear past its radius). His body
-- clears a rock in the air; only a landing on it would go wrong.
local function clearOfRocks(point: Vector3): Vector3
	local p = flat(point)
	local now = clock()
	for _ = 1, 3 do -- rocks can stand close: a few passes
		local moved = false
		for _, cover in covers do
			if cover.goneUntil > now then
				continue
			end
			local off = p - flat(cover.at)
			local need = cover.radius * 1.1 + LP.clear
			if off.Magnitude < need then
				p = flat(cover.at) + (if off.Magnitude > 0.1 then off.Unit else Vector3.xAxis) * need
				moved = true
			end
		end
		if not moved then
			break
		end
	end
	return Vector3.new(p.X, point.Y, p.Z)
end

-- Where a leap comes down for `aim`: outside, beside any rock there (he goes
-- over rocks); in the hall, short of the first pillar on the way (he would
-- only crash into it).
local function landingFor(npc: Npc, aim: Vector3): Vector3
	if npc.phase == 1 then
		return keepIn(npc, clearOfRocks(keepIn(npc, aim, 8)), 6)
	end
	aim = keepIn(npc, aim, 8)
	local from = npc.root.Position
	local to = Vector3.new(aim.X, from.Y, aim.Z)
	local hit = Workspace:Raycast(from, to - from, pillarParams())
	if hit == nil then
		return aim
	end
	local dir = flat(to - from)
	if dir.Magnitude < 1e-3 then
		return aim
	end
	local short = flat(hit.Position) - dir.Unit * (3 * S)
	local back = flat(from)
	-- Never behind where he stands.
	if (short - back):Dot(dir) <= 0 then
		short = back
	end
	return Vector3.new(short.X, aim.Y, short.Z)
end

local function startMove(npc: Npc, move: string, now: number, targetRoot: BasePart?)
	if move ~= "stomp" then
		npc.lastMove = move -- the stomp answers crowding; it doesn't count against a repeat
	end
	clearMoveAttributes(npc.model)
	local aim = if targetRoot then targetRoot.Position else npc.root.Position + npc.root.CFrame.LookVector * 20
	npc.aimAt = aim
	npc.aimSentAt = -math.huge
	npc.shots = 0
	npc.rock = nil
	npc.markAt = nil
	npc.snapped = false
	npc.grabDir = nil
	npc.lunging = false
	npc.thrown = false
	npc.rings = 0
	npc.lanes = {}
	npc.drawn = 0
	npc.leapTo = nil
	npc.leaping = false
	npc.landed = false
	npc.stepAt = -math.huge
	npc.moveEnraged = npc.enraged
	npc.heading = nil
	npc.running = false
	npc.caught = false
	npc.stopAt = nil
	npc.lassoTo = nil
	npc.lassoBlocked = false
	npc.lassoLanded = false
	npc.leashed = nil
	npc.fanFor = 0
	npc.fanRoot = nil
	npc.crowdedSince = nil -- the stomp's dwell counts afresh after every move
	setState(npc, move, now)
	if move == "rifle" then
		npc.model:SetAttribute("Shots", Judge.rifleShots(npc.enraged))
		sendAim(npc, now)
	elseif move == "quickdraw" then
		npc.model:SetAttribute("Shots", Judge.quickdrawShots(npc.enraged))
	elseif move == "stomp" then
		npc.humanoid.WalkSpeed = 0
		npc.model:SetAttribute("StompAt", now + SP.windup)
	elseif move == "leash" then
		npc.humanoid.WalkSpeed = 0
	elseif move == "chase" then
		npc.humanoid.WalkSpeed = 0
		if npc.target then
			npc.model:SetAttribute("Hunted", (npc.target :: Player).UserId)
		end
	elseif move == "ledger" then
		-- The rock his target hides behind, or the ground under them.
		local cover = if targetRoot then coverBetween(eye(npc), targetRoot.Position) else nil
		if cover and not cover.shard and (flat(cover.at - aim)).Magnitude < L.rockBlast + 6 then
			npc.rock = cover
			npc.model:SetAttribute("LedgerRock", cover.name)
		elseif cover and cover.shard then
			npc.rock = cover
			npc.model:SetAttribute("LedgerRock", cover.name)
		else
			npc.markAt = Vector3.new(aim.X, groundAt(aim), aim.Z)
			npc.model:SetAttribute("LedgerAt", npc.markAt)
		end
	elseif move == "heels" then
		npc.humanoid.WalkSpeed = 0
	elseif move == "starsteel" then
		npc.model:SetAttribute("ThrowSeed", roll:NextInteger(1, 1e6))
	elseif move == "leap" then
		npc.humanoid.WalkSpeed = 0
		local clear = landingFor(npc, aim)
		npc.leapTo = Vector3.new(clear.X, groundAt(clear), clear.Z)
		npc.model:SetAttribute("LeapTo", npc.leapTo)
	elseif move == "dance" then
		npc.humanoid.WalkSpeed = D.walk
		npc.model:SetAttribute("RingCount", Judge.danceBeats(npc.enraged))
		npc.model:SetAttribute("RingFrom", Vector3.new(npc.root.Position.X, hallCentre.Y, npc.root.Position.Z))
	elseif move == "witness" then
		local list = playersIn(hallCentre, HALL.leash)
		npc.accused = if #list > 0 then list[roll:NextInteger(1, #list)] else npc.target
		if npc.accused then
			npc.model:SetAttribute("Accused", (npc.accused :: Player).UserId)
		end
	elseif move == "wager" then
		npc.flipHealth = npc.record.health
		npc.model:SetAttribute("CoinFrom", npc.root.CFrame:PointToWorldSpace(Judge.HAND))
	end
end

-- Which move, for a target this far off: never the same one twice running.
local function chooseMove(npc: Npc, distance: number, targetRoot: BasePart): string?
	local options = {}
	local function add(name: string, weight: number)
		for _ = 1, weight do
			table.insert(options, name)
		end
	end
	-- Behind a rock (or a pillar): the moves that go over or through it come
	-- up; far off, the ones that reach or close the distance (fight v3).
	local hidden = blocked(eye(npc), targetRoot.Position)
	local far = distance > ROAM.runFrom
	if distance >= CH.minRange and distance <= CH.maxRange then
		add("chase", if far or (hidden and npc.phase == 1) then 4 else 2)
	end
	if not hidden and distance <= QD.maxRange then
		add("quickdraw", if far then 5 else 3) -- (v4: in the rifle's place too)
	end
	if distance >= N.minRange and distance <= N.maxRange then
		add("leash", if hidden and npc.phase == 1 then 4 else 2)
	end
	if npc.phase == 1 then
		if distance <= H.maxRange then
			add("heels", 3)
		end
		-- The rifle's laser shot is out (user, 2026-12-03: "i dont think we
		-- need the 'laser power shot' move"); the quickdraw fans the hammer.
		if distance <= L.reach then
			add("ledger", if hidden then 4 else 1)
		end
		if distance >= ST.minRange and distance <= ST.maxRange then
			add("starsteel", if hidden then 3 else 2)
		end
		if distance >= LP.minRange and distance <= LP.maxRange then
			add("leap", if far or hidden then 4 else 2) -- far off or behind a rock: he comes down on them
		end
	else
		if distance <= H.maxRange then
			add("heels", 2)
		end
		if distance >= LP.minRange and distance <= LP.maxRange then
			add("leap", 2)
		end
		add("dance", 3)
		add("witness", 2)
		add("wager", 2)
	end
	if npc.lastMove then
		local kept = {}
		for _, name in options do
			if name ~= npc.lastMove then
				table.insert(kept, name)
			end
		end
		if #kept > 0 then
			options = kept
		end
	end
	if #options == 0 then
		return nil
	end
	return options[roll:NextInteger(1, #options)]
end

-- The halves -------------------------------------------------------------------------

local function standAt(npc: Npc, point: Vector3, facing: Vector3)
	local spot = Vector3.new(point.X, groundAt(point) + Judge.ROOT_Y, point.Z)
	local look = Vector3.new(facing.X, spot.Y, facing.Z)
	if flat(look - spot).Magnitude < 1e-3 then
		look = spot + Vector3.new(0, 0, -1)
	end
	npc.model:PivotTo(CFrame.lookAt(spot, look))
	npc.root.AssemblyLinearVelocity = Vector3.zero
	NpcTurn.snap(npc.root)
	NpcOwnership.claim(npc.root)
end

-- Spots `count` players can stand at: rows of 8 across `side` through `at`,
-- each row centred, later rows stepping `inward` (flat unit vectors).
local function spread(at: Vector3, side: Vector3, inward: Vector3, count: number, gap: number): { Vector3 }
	local list = {}
	for i = 1, count do
		local row = math.floor((i - 1) / 8)
		local inRow = math.min(8, count - row * 8)
		local off = ((i - 1) % 8 + 1 - (inRow + 1) / 2) * gap
		table.insert(list, at + side * off + inward * row * 6)
	end
	return list
end

-- Moves each player to a spot facing `look`, after asking Roblox to stream it to them.
local function warpAll(list: { Player }, spots: { Vector3 }, look: Vector3)
	for i, player in list do
		local root = livingRoot(player)
		local spot = spots[i]
		if root and spot and player.Character then
			task.spawn(function()
				pcall(function()
					player:RequestStreamAroundAsync(spot, 2)
				end)
				local character = player.Character
				if character and livingRoot(player) then
					local height = (root :: BasePart).Size.Y / 2
					local humanoid = character:FindFirstChildOfClass("Humanoid")
					if humanoid then
						height += humanoid.HipHeight
					end
					local at = Vector3.new(spot.X, spot.Y + height + 0.2, spot.Z)
					Movement.Warp.give(character, CFrame.lookAt(at, Vector3.new(look.X, at.Y, look.Z)))
				end
			end)
		end
	end
end

-- The first half's clothes, or the hall's bare look (the book's last dance:
-- "huge and pale and hairless", the hat off); the R6 torso hides under the
-- bare pieces. The R6 arms are always hidden once he is dressed: his sleeves
-- and fists bend at the elbow (JudgeMesh.joints), the blocks can't.
local function setOutfit(npc: Npc)
	local two = npc.phase == 2
	for _, part in npc.outfit[1] do
		part.Transparency = if two then 1 else 0
	end
	for _, part in npc.outfit[2] do
		part.Transparency = if two then 0 else 1
	end
	if #npc.outfit[2] > 0 then
		local torso = npc.model:FindFirstChild("Torso")
		if torso and torso:IsA("BasePart") then
			torso.Transparency = if two then 1 else 0
		end
		for _, name in { "Right Arm", "Left Arm" } do
			local part = npc.model:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				part.Transparency = 1
			end
		end
	end
end

local function setPhase(npc: Npc, phase: number)
	npc.phase = phase
	npc.roarPending = false
	setOutfit(npc)
	npc.model:SetAttribute("Phase", phase)
	npc.model:SetAttribute("Arena", middle(npc))
	local row = NpcTypes[Judge.NPC_TYPE]
	local max = if phase == 2 then Judge.HEALTH_TWO else row.health
	npc.record.maxHealth = max
	npc.model:SetAttribute("MaxHealth", max)
	services.Entities.restore(npc.record, phase == 2) -- the hall is the same fight: keep who fought the first half
	npc.enraged = false
	npc.model:SetAttribute("Enraged", false)
	setProps(npc)
end

-- Whether anything can hurt him: bullets (his hitboxes answer raycasts) and
-- area effects such as Brands (Entities.within only asks `alive`). Off
-- from his fall to the end of the cut scene, and from the bow until he is back.
local function setTouchable(npc: Npc, on: boolean)
	services.Entities.setTargetable(npc.record, on)
	npc.record.alive = on and npc.record.health > 0
end

-- Back to the water hole, at full health, asleep.
local function reset(npc: Npc, now: number)
	npc.generation += 1
	npc.root.Anchored = false
	clearMoveAttributes(npc.model)
	npc.target = nil
	npc.lastMove = nil
	npc.emptySince = nil
	setPhase(npc, 1)
	standAt(npc, centre, entrance)
	npc.calmSince = now
	npc.model:SetAttribute("Alert", false)
	setTouchable(npc, true)
	setState(npc, "idle", now)
end

-- First half beaten (at no health): down on a knee, then the curtain.
local function fall(npc: Npc)
	local now = clock()
	clearMoveAttributes(npc.model)
	setTouchable(npc, false)
	npc.fighters = playersIn(centre, ARENA.leash)
	npc.moved = false
	setState(npc, "fallen", now)
end

-- Second half beaten: the bow, then everyone back outside.
local function beaten(npc: Npc)
	local now = clock()
	clearMoveAttributes(npc.model)
	setTouchable(npc, false)
	npc.fighters = playersIn(hallCentre, HALL.leash + 10)
	npc.moved = false
	setState(npc, "beaten", now)
end

-- Thinking ---------------------------------------------------------------------

-- His target is hidden from him: a spot `keep` off them, round from where he
-- stands (his circling side first), that he could see them from; nil if none.
local function flankGoal(npc: Npc, targetRoot: BasePart, keep: number): Vector3?
	local away = flat(npc.root.Position - targetRoot.Position)
	local base = Judge.bearing(if away.Magnitude > 1e-3 then away else -flat(npc.root.CFrame.LookVector))
	local eyeY = npc.root.Position.Y + Judge.EYE.Y -- the ground is level enough: his own eye height
	for _, turn in ROAM.flank do
		for _, side in { npc.circle, -npc.circle } do
			local spot = keepIn(npc, targetRoot.Position + Judge.dirOf(base + side * turn) * keep, 8)
			local from = Vector3.new(spot.X, eyeY, spot.Z)
			if not blocked(from, targetRoot.Position) then
				return spot
			end
			if turn >= math.pi then
				break -- straight across: one spot, not two
			end
		end
	end
	return nil
end

local function think(npc: Npc, now: number)
	if not npc.enraged and npc.record.health <= npc.record.maxHealth * Judge.ENRAGED then
		npc.enraged = true
		npc.model:SetAttribute("Enraged", true)
		npc.roarPending = npc.record.alive == true -- he roars as soon as the move under way ends
	end

	if npc.state == "idle" then
		local target = pickTarget(npc, ARENA.aggro)
		if target then
			npc.target = target
			npc.calmSince = now
			npc.model:SetAttribute("Alert", true)
			setState(npc, "taunt", now)
		end
		return
	end

	-- In the hall with nobody left standing: it starts over outside.
	if npc.phase == 2 and npc.state ~= "cutscene" and npc.state ~= "beaten" and npc.state ~= "fade" then
		if #playersIn(hallCentre, HALL.leash + 10) == 0 then
			npc.emptySince = npc.emptySince or now
			if now - (npc.emptySince :: number) >= WIPE then
				reset(npc, now)
				return
			end
		else
			npc.emptySince = nil
		end
	end

	if npc.state ~= "roam" then
		return
	end

	npc.target = pickTarget(npc, leash(npc))
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	if npc.roarPending then
		npc.roarPending = false -- nobody left to roar at: let it go
		if targetRoot then
			npc.roared = false
			setState(npc, "roar", now)
			return
		end
	end
	local position = npc.root.Position
	if targetRoot == nil then
		if npc.phase == 2 then
			npc.humanoid:MoveTo(position)
			return
		end
		if now - npc.calmSince < ARENA.calm then
			npc.humanoid:MoveTo(position)
			return
		end
		if npc.record.health < npc.record.maxHealth then
			services.Entities.restore(npc.record)
		end
		if npc.enraged then
			npc.enraged = false
			npc.roarPending = false
			npc.model:SetAttribute("Enraged", false)
		end
		npc.model:SetAttribute("Alert", false)
		if flat(centre - position).Magnitude < 4 then
			setState(npc, "idle", now)
			return
		end
		npc.humanoid.WalkSpeed = ROAM.wander
		npc.humanoid:MoveTo(centre)
		return
	end

	npc.calmSince = now
	npc.model:SetAttribute("Alert", true)
	-- Anyone staying right on him between moves: the stomp (STOMP), when ready.
	if #playersNear(Judge.base(npc.root.CFrame).Position, SP.near) == 0 then
		npc.crowdedSince = nil
	elseif npc.crowdedSince == nil then
		npc.crowdedSince = now
	end
	if npc.crowdedSince and now - npc.crowdedSince >= SP.dwell and now >= npc.stompReady then
		npc.stompReady = now + NpcStatus.cooldown(npc.model, SP.windup + (if npc.enraged then SP.cooldownEnraged else SP.cooldown))
		startMove(npc, "stomp", now, targetRoot)
		return
	end
	local distance = flat(targetRoot.Position - position).Magnitude
	if now >= npc.nextMove then
		local move = chooseMove(npc, distance, targetRoot)
		if move then
			startMove(npc, move, now, targetRoot)
			return
		end
	elseif now >= npc.nextMove - ROAM.ready then
		npc.humanoid:MoveTo(position)
		return
	end
	-- Walk round the target, ROAM.keep off it (closer in the hall).
	local keep = if npc.phase == 2 then ROAM.keep * 0.75 else ROAM.keep
	local away = flat(position - targetRoot.Position)
	away = if away.Magnitude > 1e-3 then away.Unit else -flat(npc.root.CFrame.LookVector)
	if roll:NextNumber() < ROAM.flip * THINK then
		npc.circle = -npc.circle
	end
	-- Hidden from him: round the rock or pillar to a spot that sees them, running.
	local hidden = blocked(eye(npc), targetRoot.Position)
	local flanking = if hidden then flankGoal(npc, targetRoot, keep) else nil
	local kept = flanking
	if kept == nil then
		local goal = targetRoot.Position + Judge.dirOf(Judge.bearing(away) + npc.circle * ROAM.step) * keep
		kept = keepIn(npc, goal, 8)
		if flat((kept :: Vector3) - goal).Magnitude > 1 then
			npc.circle = -npc.circle
		end
	end
	npc.humanoid.WalkSpeed = if hidden or distance > ROAM.runFrom then ROAM.run else ROAM.speed
	npc.humanoid:MoveTo(kept :: Vector3)
end

-- Moves -----------------------------------------------------------------------------

local function turnTo(npc: Npc, want: Vector3?, rate: number, dt: number)
	NpcTurn.toward(npc.root, want, rate, dt)
end

local function bullet(npc: Npc, origin: Vector3, aim: Vector3, gun: any)
	local offset = aim - origin
	if offset.Magnitude < 1 then
		return
	end
	local velocity = Ballistics.launch(origin, aim, gun.bulletSpeed, gun.bulletDrop)
	local skip = services.PlayerHitboxes.characters()
	for _, part in npc.record.hitboxes do
		table.insert(skip, part)
	end
	table.insert(skip, npc.model)
	services.Projectiles.fire({
		origin = origin,
		velocity = velocity,
		gun = gun,
		model = npc.model,
		group = services.PlayerHitboxes.BULLET_GROUP,
		skip = skip,
	})
	Net.toAll("Results", {
		kind = "shot",
		origin = origin,
		velocity = velocity,
		drop = gun.bulletDrop,
		life = Ballistics.life(gun),
		model = npc.model,
	})
end

-- A gun move's shots (`g`: Judge.RIFLE; the quickdraw had them until v4): each tracks the target
-- (the sight line, AimAt), locks (LockAt), then fires from `muzzlePoint`
-- (root space) and plays `kick`.
local function gunShots(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?, g: any, total: number,
	muzzlePoint: Vector3, turnRate: number, kick: string)
	local nextShot = npc.shots + 1
	if nextShot > total then
		return
	end
	local lockAt = Judge.lockAt(g, nextShot)
	if t < lockAt then
		-- Tracking: the sight line follows the target's chest.
		if targetRoot then
			turnTo(npc, targetRoot.Position - npc.root.Position, turnRate, dt)
			-- Where they will be: running on one way runs into the shot.
			local ahead = flat(targetRoot.AssemblyLinearVelocity) * g.lead
			npc.aimAt = targetRoot.Position + ahead + Vector3.new(0, 0.6, 0)
		end
		sendAim(npc, now)
		return
	end
	-- Locked: the line holds still; the shot goes at the end of the lock.
	if npc.model:GetAttribute("LockAt") ~= npc.stateAt + lockAt then
		npc.model:SetAttribute("AimAt", npc.aimAt)
		npc.model:SetAttribute("LockAt", npc.stateAt + lockAt)
	end
	turnTo(npc, nil, turnRate, dt)
	if t >= Judge.fireAt(g, nextShot) and npc.aimAt then
		npc.shots = nextShot
		npc.model:SetAttribute("LockAt", nil) -- the next shot tracks again before it locks
		local muzzle = npc.root.CFrame:PointToWorldSpace(muzzlePoint)
		local aim = npc.aimAt :: Vector3
		-- On past the aim point, so a miss carries on into the distance.
		local far = muzzle + (aim - muzzle).Unit * g.gun.range
		bullet(npc, muzzle, far, g.gun)
		playOnce(npc, kick)
	end
end

local function rifle(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	gunShots(npc, now, t, dt, targetRoot, R, Judge.rifleShots(npc.moveEnraged), Judge.MUZZLE, TURN_AIM, "RifleKick")
	if t >= Judge.rifleDone(npc.moveEnraged) then
		endMove(npc, now)
	end
end

local TURN_FAN = 10 -- radians a second: 1.7 between shots, past the cone, so he faces each in time
local FAN_CONE = math.cos(math.rad(QD.cone))
local FAN_FIRE = math.cos(math.rad(QD.fire))

-- Who shot `i` of the fan goes at (picked once, as the shot before it goes):
-- everyone in the fight he can see within range and in front of him
-- (QD.cone), his target first, the rest in a fixed order; nil if nobody.
-- The first shot can go at his target anywhere: the draw gives him time to turn.
local function fanVictim(npc: Npc, i: number, targetRoot: BasePart?): BasePart?
	local here = npc.root.Position
	local look = flat(npc.root.CFrame.LookVector)
	look = if look.Magnitude > 1e-3 then look.Unit else Vector3.zAxis
	local from = eye(npc)
	local seen: { { root: BasePart, key: number } } = {}
	for _, player in playersIn(middle(npc), leash(npc)) do
		local root = livingRoot(player)
		local off = if root then flat(root.Position - here) else Vector3.zero
		local ahead = off.Magnitude < 1 or off.Unit:Dot(look) >= FAN_CONE or (i == 1 and root == targetRoot)
		if root and ahead and off.Magnitude <= QD.maxRange and not blocked(from, root.Position) then
			table.insert(seen, { root = root, key = if root == targetRoot then -math.huge else player.UserId })
		end
	end
	if #seen == 0 then
		return nil
	end
	table.sort(seen, function(a, b)
		return a.key < b.key
	end)
	return seen[(i - 1) % #seen + 1].root
end

-- Fan the hammer (QUICKDRAW): the pistol up level, then a shot every
-- QD.every, each at the next player he can see, sidestepping round his
-- target the while. Nobody in sight: the shots go at his target's cover.
local function quickdraw(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local here = npc.root.Position
	local total = Judge.quickdrawShots(npc.moveEnraged)
	local nextShot = npc.shots + 1
	if nextShot <= total and npc.fanFor ~= nextShot then
		npc.fanFor = nextShot
		npc.fanRoot = fanVictim(npc, nextShot, targetRoot) or targetRoot
	end
	local victim = if nextShot <= total then npc.fanRoot else targetRoot
	turnTo(npc, if victim then victim.Position - here else nil, TURN_FAN, dt)
	-- Sidestepping round the target, closing in if far off.
	if targetRoot and t >= QD.draw * 0.5 and now - npc.stepAt >= 0.2 then
		npc.stepAt = now
		local toward = flat(targetRoot.Position - here)
		if toward.Magnitude > 1 then
			local side = Vector3.yAxis:Cross(toward.Unit) * npc.circle
			local goal = here + side * 6 + (if toward.Magnitude > QD.far then toward.Unit * 4 else Vector3.zero)
			local kept = keepIn(npc, goal, 8)
			if flat(kept - goal).Magnitude > 1 then
				npc.circle = -npc.circle -- the sand's edge: the other way
			end
			npc.humanoid.WalkSpeed = QD.strafe
			npc.humanoid:MoveTo(kept)
		end
	end
	if nextShot <= total and t >= Judge.quickdrawShot(nextShot) then
		npc.shots = nextShot
		local muzzle = npc.root.CFrame:PointToWorldSpace(Judge.PISTOL)
		local look = flat(npc.root.CFrame.LookVector)
		local aim: Vector3? = nil
		if victim then
			-- A little ahead of where they run, with scatter: keep changing direction.
			local ahead = flat(victim.AssemblyLinearVelocity) * QD.lead
			local scatter = Vector3.new(roll:NextNumber(-1, 1), roll:NextNumber(-0.4, 0.4), roll:NextNumber(-1, 1)) * QD.scatter
			aim = victim.Position + ahead + scatter + Vector3.new(0, 0.4, 0)
			-- Only where the pistol points: never back through him.
			local off = flat((aim :: Vector3) - here)
			if off.Magnitude < 1 or look.Magnitude < 1e-3 or off.Unit:Dot(look.Unit) < FAN_FIRE then
				aim = nil
			end
		end
		if aim == nil and look.Magnitude > 1e-3 then
			aim = muzzle + look.Unit * 20 -- nobody in front of the pistol: straight ahead
		end
		if aim and ((aim :: Vector3) - muzzle).Magnitude > 1 then
			bullet(npc, muzzle, muzzle + ((aim :: Vector3) - muzzle).Unit * QD.gun.range, QD.gun)
		end
		playOnce(npc, "PistolKick")
	end
	if t >= Judge.quickdrawDone(npc.moveEnraged) then
		npc.humanoid:MoveTo(npc.root.Position)
		endMove(npc, now)
	end
end

local function ledger(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local focus = if npc.rock then npc.rock.at else npc.markAt
	if focus then
		turnTo(npc, focus - npc.root.Position, TURN_FAST, dt)
	end
	if not npc.snapped and t >= Judge.ledgerSnap() then
		npc.snapped = true
		playOnce(npc, "LedgerSnap")
		local at, radius
		if npc.rock then
			local cover = npc.rock :: Cover
			at, radius = cover.at, L.rockBlast
			if cover.goneUntil <= now then
				cover.goneUntil = now + (if cover.shard then 0.05 else Judge.COVER.back)
				showCover(cover, false)
			end
		else
			at, radius = npc.markAt :: Vector3, L.groundBlast
		end
		npc.model:SetAttribute("SnapAt", now)
		for _, player in playersNear(at, radius) do
			hurt(player, L.damage)
			local root = livingRoot(player)
			if root then
				local out = flat(root.Position - at)
				knock(player, (if out.Magnitude > 0.1 then out.Unit else Vector3.new(0, 0, 1)) * L.throw)
			end
		end
	end
	if t >= Judge.ledgerDone() then
		endMove(npc, now)
	end
end

local function heels(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local here = npc.root.Position
	if t < H.windup then
		if targetRoot and t < H.aimUntil then
			local want = flat(targetRoot.Position - here)
			npc.grabDir = if want.Magnitude > 0.1 then want.Unit else flat(npc.root.CFrame.LookVector).Unit
		end
		local dir = npc.grabDir or flat(npc.root.CFrame.LookVector).Unit
		turnTo(npc, dir, TURN_FAST, dt)
		local from = Vector3.new(here.X, here.Y - Judge.ROOT_Y, here.Z)
		npc.model:SetAttribute("GrabFrom", from)
		npc.model:SetAttribute("GrabTo", from + dir * H.length)
		return
	end
	local dir = npc.grabDir or flat(npc.root.CFrame.LookVector).Unit
	if t < H.windup + H.lunge then
		if not npc.lunging then
			npc.lunging = true
			playOnly(npc, { "GrabFling" })
			npc.humanoid.WalkSpeed = H.travel / H.lunge
			npc.humanoid:MoveTo(keepIn(npc, here + dir * H.travel, 6))
		end
		-- Whoever the hand reaches: from his chest out along the strip.
		local reachEnd = here + dir * (H.length * 0.55)
		local side = dir:Cross(Vector3.yAxis)
		for _, player in Players:GetPlayers() do
			if npc.hit[player] then
				continue
			end
			local root = livingRoot(player)
			if root == nil then
				continue
			end
			local rel = flat(root.Position - here)
			local along = rel:Dot(dir)
			local across = math.abs(rel:Dot(side))
			local high = root.Position.Y - (here.Y - Judge.ROOT_Y)
			if along >= -2 and along <= (reachEnd - here).Magnitude + 2 and across <= H.width / 2 and high < 12 then
				npc.hit[player] = true
				hurt(player, H.damage)
				-- Hurled out to his right and on ahead.
				local right = npc.root.CFrame.RightVector
				knock(player, (flat(right) * 0.85 + dir * 0.5).Unit * H.throw)
				npc.model:SetAttribute("CaughtAt", now)
			end
		end
		return
	end
	if npc.lunging then
		npc.lunging = false
		npc.humanoid.WalkSpeed = 0
		npc.humanoid:MoveTo(npc.root.Position)
	end
	if t >= Judge.heelsDone() then
		endMove(npc, now)
	end
end

local function leadPoint(player: Player?, root: BasePart, seconds: number): Vector3
	local v = flat(root.AssemblyLinearVelocity)
	return root.Position + v * seconds
end

local function starsteel(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if targetRoot then
		turnTo(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
	end
	if t >= ST.warn and t < Judge.starsteelThrow() and targetRoot then
		local aim = keepIn(npc, leadPoint(npc.target, targetRoot, ST.flight * ST.lead), 4)
		aim = Vector3.new(aim.X, groundAt(aim), aim.Z)
		npc.aimAt = aim
		if now - npc.aimSentAt >= AIM_SEND then
			npc.aimSentAt = now
			npc.model:SetAttribute("ThrowTo", aim)
		end
	end
	if not npc.thrown and t >= Judge.starsteelThrow() then
		npc.thrown = true
		playOnly(npc, { "Hurl" })
		local from = npc.root.CFrame:PointToWorldSpace(Judge.OVERHEAD)
		local to = npc.aimAt or (npc.root.Position + flat(npc.root.CFrame.LookVector) * 30)
		local seed = (npc.model:GetAttribute("ThrowSeed") :: number?) or 1
		npc.model:SetAttribute("ThrowTo", to)
		npc.model:SetAttribute("ThrowFrom", from)
		npc.model:SetAttribute("ThrowAt", now)
		table.insert(flights, { from = from, to = to, leaves = now, lands = now + ST.flight, seed = seed })
	end
	if t >= Judge.starsteelDone() then
		endMove(npc, now)
	end
end

local function dance(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if targetRoot then
		turnTo(npc, targetRoot.Position - npc.root.Position, TURN_RATE, dt)
		-- He jigs toward them as he plays, so the rings come from somewhere new each beat.
		if t >= D.windup and now - npc.stepAt >= 0.25 then
			npc.stepAt = now
			local here = npc.root.Position
			local off = flat(targetRoot.Position - here)
			local goal = if off.Magnitude > 9 then targetRoot.Position - off.Unit * 8 else here
			npc.humanoid:MoveTo(keepIn(npc, goal, 8))
		end
	end
	local count = Judge.danceBeats(npc.moveEnraged)
	while npc.rings < count and t >= Judge.ringAt(npc.rings + 1) do
		npc.rings += 1
		local origin = Vector3.new(npc.root.Position.X, hallCentre.Y, npc.root.Position.Z)
		npc.model:SetAttribute("RingFrom", origin)
		npc.model:SetAttribute("RingFrom" .. npc.rings, origin) -- he walks as he plays: each ring has its own
		npc.model:SetAttribute("RingAt" .. npc.rings, npc.stateAt + Judge.ringAt(npc.rings))
		table.insert(rings, { origin = origin, at = npc.stateAt + Judge.ringAt(npc.rings), resolved = {}, p = D })
	end
	if t >= Judge.danceDone(npc.moveEnraged) then
		npc.humanoid:MoveTo(npc.root.Position)
		endMove(npc, now)
	end
end

-- Up, to come down on `landing` `flight` seconds from now (the wolves'
-- pounce: a push across, gravity for the arc; LeapAt is when he lands).
local function launch(npc: Npc, landing: Vector3, flight: number, landAt: number)
	npc.leaping = true
	npc.model:SetAttribute("LeapTo", landing)
	npc.model:SetAttribute("LeapAt", landAt)
	playOnly(npc, { "LeapAir" })
	local from = npc.root.Position
	local across = flat(landing - from) / flight
	npc.push.VectorVelocity = across
	npc.push.Enabled = true
	npc.humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	local rise = 0.5 * Workspace.Gravity * flight + (landing.Y + Judge.ROOT_Y - from.Y) / flight
	npc.root.AssemblyLinearVelocity = Vector3.new(across.X, rise, across.Z)
end

-- Down: the slam on everyone within `radius`, then the shock wall (LEAP.wave).
-- `clip` is the slam's clip: LeapLand unless the move's own clip already
-- lands it (the stomp).
local function land(npc: Npc, now: number, radius: number, damage: number, throw: number, clip: string?)
	npc.leaping = false
	npc.landed = true
	npc.push.Enabled = false
	local v = npc.root.AssemblyLinearVelocity
	npc.root.AssemblyLinearVelocity = Vector3.new(0, math.min(v.Y, 0), 0)
	playOnly(npc, { clip or "LeapLand" })
	local here = npc.root.Position
	npc.humanoid:MoveTo(here) -- not back to where he left from
	local at = Vector3.new(here.X, groundAt(here), here.Z)
	npc.model:SetAttribute("LeapTo", at)
	npc.model:SetAttribute("LandAt", now)
	local slammed: { [Player]: boolean } = {}
	for _, player in playersNear(at, radius) do
		slammed[player] = true
		hurt(player, damage)
		local root = livingRoot(player)
		if root then
			local out = flat(root.Position - at)
			knock(player, (if out.Magnitude > 0.1 then out.Unit else Vector3.new(0, 0, 1)) * throw)
		end
	end
	-- The wall then rolls out; whoever the slam threw is past caring about it.
	table.insert(rings, { origin = at, at = now, resolved = slammed, p = LP.wave })
end

-- The leap: crouched, the disc following where he will land; up; down on
-- them with a slam, and a shock wall rolling out to jump.
local function leap(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < LP.crouch then
		if targetRoot and t < LP.aimUntil then
			local aim = landingFor(npc, targetRoot.Position + flat(targetRoot.AssemblyLinearVelocity) * LP.lead)
			npc.leapTo = Vector3.new(aim.X, groundAt(aim), aim.Z)
			if now - npc.aimSentAt >= AIM_SEND then
				npc.aimSentAt = now
				npc.model:SetAttribute("LeapTo", npc.leapTo)
			end
		end
		if npc.leapTo then
			turnTo(npc, (npc.leapTo :: Vector3) - npc.root.Position, TURN_FAST, dt)
		end
		return
	end
	local landing = npc.leapTo or (npc.root.Position + flat(npc.root.CFrame.LookVector) * 30)
	if not npc.leaping and not npc.landed then
		launch(npc, landing, LP.flight, npc.stateAt + Judge.leapLand())
	end
	if npc.leaping then
		turnTo(npc, flat(landing - npc.root.Position), TURN_FAST, dt)
		if t >= Judge.leapLand() then
			land(npc, now, LP.radius, LP.damage, LP.throw)
		end
		return
	end
	turnTo(npc, if targetRoot then targetRoot.Position - npc.root.Position else nil, TURN_RATE, dt)
	if t >= Judge.leapDone() then
		endMove(npc, now)
	end
end

-- The stomp (STOMP): his knee hauled up high while the red ring closes at his
-- feet, then the foot slammed down where he stands (the Stomp clip lands it
-- at SP.windup): the slam and the shock wall, as a leap lands.
local function stomp(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if not npc.landed then
		turnTo(npc, if targetRoot then targetRoot.Position - npc.root.Position else nil, TURN_FAST, dt)
		if t >= SP.windup then
			land(npc, now, SP.radius, SP.damage, SP.throw, "Stomp")
		end
		return
	end
	if t >= SP.windup + SP.recover then
		endMove(npc, now)
	end
end

-- The leash: the noose whirled, thrown over any rock to where the ring
-- shows; whoever it falls on is yanked toward him, then he leaps on them,
-- the landing following them until just before he comes down.
local function leashMove(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local lands = Judge.leashLands()
	if t < N.whirl then
		if targetRoot then
			turnTo(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
			if t < N.aimUntil then
				local aim = keepIn(npc, leadPoint(npc.target, targetRoot, N.lead), 4)
				npc.lassoTo = Vector3.new(aim.X, groundAt(aim), aim.Z)
				if now - npc.aimSentAt >= AIM_SEND then
					npc.aimSentAt = now
					npc.model:SetAttribute("LassoTo", npc.lassoTo)
				end
			end
		end
		return
	end
	if not npc.thrown then
		npc.thrown = true
		playOnly(npc, { "LassoThrow" })
		local hand = npc.root.CFrame:PointToWorldSpace(Judge.LASSO)
		local to = npc.lassoTo or Judge.base(npc.root.CFrame).Position + flat(npc.root.CFrame.LookVector) * 30
		if npc.phase == 2 then
			-- The hall's pillars reach the ceiling: one in the way catches the noose.
			local low = Vector3.new(hand.X, to.Y + 6, hand.Z)
			local hit = Workspace:Raycast(low, Vector3.new(to.X, to.Y + 6, to.Z) - low, pillarParams())
			if hit then
				to = Vector3.new(hit.Position.X, to.Y, hit.Position.Z)
				npc.lassoBlocked = true
			end
		end
		npc.lassoTo = to
		npc.model:SetAttribute("LassoTo", to)
		npc.model:SetAttribute("LassoFrom", hand)
		npc.model:SetAttribute("LassoAt", now)
	end
	if t < lands then
		return
	end
	if not npc.lassoLanded then
		npc.lassoLanded = true
		playOnly(npc, { "Yank" })
		-- Caught: whoever is nearest the ring's middle, inside it.
		local at = npc.lassoTo :: Vector3
		local best = math.huge
		if not npc.lassoBlocked then
			for _, player in playersNear(at, N.radius) do
				local root = livingRoot(player) :: BasePart
				local d = flat(root.Position - at).Magnitude
				if d < best then
					npc.leashed, best = player, d
				end
			end
		end
		local caught = npc.leashed
		if caught then
			npc.model:SetAttribute("Leashed", caught.UserId)
			npc.model:SetAttribute("LeashAt", now)
			hurt(caught, N.damage)
			local root = livingRoot(caught)
			if root then
				-- The yank: dragged toward him (a rock in the way stops them on it).
				local toward = flat(npc.root.Position - root.Position)
				local pull = math.clamp(toward.Magnitude - N.keep, 0, N.pull)
				if pull > 2 then
					knock(caught, toward.Unit * (pull / Judge.KNOCK_CARRY))
				end
			end
		end
	end
	local caught = npc.leashed
	if caught == nil then
		-- Missed: he reels it in.
		if t >= lands + N.reel then
			endMove(npc, now)
		end
		return
	end
	local caughtRoot = livingRoot(caught)
	local launchAt = Judge.leashLaunch()
	local smashAt = Judge.leashSmash()
	if t < launchAt then
		if caughtRoot then
			turnTo(npc, caughtRoot.Position - npc.root.Position, TURN_FAST, dt)
		end
		return
	end
	if not npc.leaping and not npc.landed then
		local aim = if caughtRoot then caughtRoot.Position else npc.root.Position + flat(npc.root.CFrame.LookVector) * 20
		local spot = landingFor(npc, aim)
		npc.leapTo = Vector3.new(spot.X, groundAt(spot), spot.Z)
		launch(npc, npc.leapTo :: Vector3, N.air, npc.stateAt + smashAt)
	end
	if npc.leaping then
		-- On the rope: the landing follows them until just before he comes down.
		local left = smashAt - t
		if caughtRoot and left > N.homeUntil then
			local spot = landingFor(npc, caughtRoot.Position)
			npc.leapTo = Vector3.new(spot.X, (npc.leapTo :: Vector3).Y, spot.Z)
			npc.push.VectorVelocity = flat((npc.leapTo :: Vector3) - npc.root.Position) / math.max(left, 0.1)
			if now - npc.aimSentAt >= AIM_SEND then
				npc.aimSentAt = now
				npc.model:SetAttribute("LeapTo", npc.leapTo)
			end
		end
		turnTo(npc, flat((npc.leapTo :: Vector3) - npc.root.Position), TURN_FAST, dt)
		if t >= smashAt then
			land(npc, now, N.slam, N.slamDamage, N.throw)
		end
		return
	end
	if t >= smashAt + LP.smash + N.recover then
		endMove(npc, now)
	end
end

-- The chase: a rock (or a starsteel shard) just ahead of him bursts, and
-- its pieces hit whoever hid behind it (once a chase: npc.hit false =
-- shards only, he can still run into them). Outside only: the hall lies
-- right under the rocks.
local function smashAhead(npc: Npc, here: Vector3, heading: Vector3, now: number)
	if npc.phase ~= 1 then
		return
	end
	local side = heading:Cross(Vector3.yAxis)
	for _, cover in covers do
		if cover.goneUntil > now then
			continue
		end
		local rel = flat(cover.at - here)
		local along = rel:Dot(heading)
		local across = math.abs(rel:Dot(side))
		local reach = cover.radius * 1.1
		if along > -reach and along < reach + CH.smash + 1.3 * S and across < reach + 1.3 * S then
			cover.goneUntil = now + (if cover.shard then 0.05 else Judge.COVER.back)
			showCover(cover, false)
			npc.model:SetAttribute("Smashed", cover.name)
			npc.model:SetAttribute("SmashAt", now)
			for _, player in playersNear(cover.at, reach + CH.shards) do
				if npc.hit[player] ~= nil then
					continue
				end
				npc.hit[player] = false
				hurt(player, CH.shardDamage)
				local root = livingRoot(player)
				if root then
					local out = flat(root.Position - cover.at)
					knock(player, (if out.Magnitude > 0.1 then out.Unit else heading) * CH.shardThrow)
				end
			end
		end
	end
end

-- The chase: he points them out, then runs them down, turning only so fast;
-- whoever he runs into is bowled over. Done once he has his target or his
-- time is up: a skid, then he turns round.
local function chase(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local here = npc.root.Position
	if t < CH.windup then
		if targetRoot then
			turnTo(npc, targetRoot.Position - here, TURN_FAST, dt)
			local want = flat(targetRoot.Position - here)
			npc.heading = if want.Magnitude > 0.1 then want.Unit else nil
		end
		return
	end
	local heading = npc.heading or flat(npc.root.CFrame.LookVector).Unit
	-- In the hall nothing bursts: a pillar just ahead stops him short.
	local walled = npc.stopAt == nil
		and npc.running
		and npc.phase ~= 1
		and Workspace:Raycast(here, heading * (CH.reach * 0.7), pillarParams()) ~= nil
	if npc.stopAt == nil and (npc.caught or walled or t >= CH.windup + Judge.chaseRun(npc.moveEnraged)) then
		-- The skid: on a little way, slowing, then he turns round.
		npc.stopAt = t
		npc.running = false
		npc.humanoid.WalkSpeed = CH.speed * 0.5
		npc.humanoid:MoveTo(keepIn(npc, here + heading * (CH.speed * 0.5 * CH.skid), 6))
	end
	if npc.stopAt then
		if t >= (npc.stopAt :: number) + CH.skid and npc.humanoid.WalkSpeed > 0 then
			npc.humanoid.WalkSpeed = 0
			npc.humanoid:MoveTo(here)
		end
		turnTo(npc, if targetRoot then targetRoot.Position - here else nil, TURN_RATE, dt)
		if t >= (npc.stopAt :: number) + CH.skid + CH.recover then
			endMove(npc, now)
		end
		return
	end
	if not npc.running then
		npc.running = true
		playOnly(npc, {}) -- the point lets go; baseClips' run takes over
		npc.humanoid.WalkSpeed = CH.speed
	end
	-- Steer at them, only so fast: a late sidestep and he runs on past.
	if targetRoot then
		local want = flat(targetRoot.Position - here)
		if want.Magnitude > 0.5 then
			local a = Judge.bearing(heading)
			local turn = (Judge.bearing(want) - a + math.pi) % (2 * math.pi) - math.pi
			heading = Judge.dirOf(a + math.clamp(turn, -CH.turn * dt, CH.turn * dt))
		end
	end
	npc.heading = heading
	turnTo(npc, heading, TURN_FAST, dt)
	if now - npc.stepAt >= 0.1 then
		npc.stepAt = now
		npc.humanoid:MoveTo(keepIn(npc, here + heading * 30, 6))
	end
	smashAhead(npc, here, heading, now)
	-- Whoever he runs into: bowled over, out to the side they were on.
	local side = heading:Cross(Vector3.yAxis)
	for _, player in Players:GetPlayers() do
		if npc.hit[player] then
			continue
		end
		local root = livingRoot(player)
		if root == nil then
			continue
		end
		local rel = flat(root.Position - here)
		local along = rel:Dot(heading)
		local across = rel:Dot(side)
		local high = root.Position.Y - (here.Y - Judge.ROOT_Y)
		if along >= -2 and along <= CH.reach and math.abs(across) <= CH.width / 2 and high < 14 then
			npc.hit[player] = true
			hurt(player, CH.damage)
			knock(player, (heading * 0.6 + (if across >= 0 then side else -side) * 0.8).Unit * CH.throw)
			npc.model:SetAttribute("CaughtAt", now)
			playOnce(npc, "GrabFling")
			if player == npc.target then
				npc.caught = true
			end
		end
	end
end

-- Enraged: he throws his head back and roars; everyone close is blown off him.
local function roar(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	turnTo(npc, if targetRoot then targetRoot.Position - npc.root.Position else nil, TURN_RATE * 0.5, dt)
	if not npc.roared and t >= RO.blast then
		npc.roared = true
		npc.model:SetAttribute("RoarAt", now)
		local base = Judge.base(npc.root.CFrame).Position
		for _, player in playersNear(base, RO.radius) do
			hurt(player, RO.damage)
			local root = livingRoot(player)
			if root then
				local out = flat(root.Position - base)
				knock(player, (if out.Magnitude > 0.1 then out.Unit else Vector3.new(0, 0, 1)) * RO.throw)
			end
		end
	end
	if t >= RO.duration then
		endMove(npc, now)
	end
end

local function witness(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local accusedRoot = npc.accused and livingRoot(npc.accused :: Player)
	if t < W.point then
		if accusedRoot then
			turnTo(npc, accusedRoot.Position - npc.root.Position, TURN_FAST, dt)
		end
		return
	end
	if #npc.lanes == 0 then
		-- The shades come from all round, every lane through where the accused stands.
		local at = if accusedRoot then accusedRoot.Position else npc.root.Position + flat(npc.root.CFrame.LookVector) * 20
		at = Vector3.new(at.X, hallCentre.Y, at.Z)
		local start = roll:NextNumber(0, math.pi * 2)
		for i = 1, W.shades do
			local angle = start + (i - 1) * (math.pi * 2 / W.shades) + roll:NextNumber(-0.25, 0.25)
			local dir = Judge.dirOf(angle)
			local from = inHall(at + dir * 70, 4)
			local to = inHall(at - dir * 70, 4)
			npc.lanes[i] = { from = from, to = to }
			npc.model:SetAttribute("LaneFrom" .. i, from)
			npc.model:SetAttribute("LaneTo" .. i, to)
		end
		playOnly(npc, { "Point" })
	end
	-- Each shade rushes down its lane in turn; whoever is in it as it passes is hit.
	for i, lane in npc.lanes do
		local runAt = Judge.witnessRun(i)
		if t < runAt then
			continue
		end
		local p = math.clamp((t - runAt) / W.rush, 0, 1)
		local p0 = math.clamp((t - dt - runAt) / W.rush, 0, 1)
		local a = lane.from:Lerp(lane.to, p0)
		local b = lane.from:Lerp(lane.to, p)
		local seg = flat(b - a)
		for _, player in Players:GetPlayers() do
			if npc.hit[player] then
				continue
			end
			local root = livingRoot(player)
			if root == nil or math.abs(root.Position.Y - hallCentre.Y) > 14 then
				continue
			end
			local rel = flat(root.Position - a)
			local len = seg.Magnitude
			local along = if len > 1e-3 then math.clamp(rel:Dot(seg.Unit), 0, len) else 0
			local closest = flat(a) + (if len > 1e-3 then seg.Unit * along else Vector3.zero)
			if (flat(root.Position) - closest).Magnitude <= W.width / 2 + 1 then
				npc.hit[player] = true
				hurt(player, W.damage)
				local side = flat(lane.to - lane.from).Unit:Cross(Vector3.yAxis)
				local push = if rel:Dot(side) >= 0 then side else -side
				knock(player, push * W.throw)
			end
		end
	end
	if t >= Judge.witnessDone() then
		endMove(npc, now)
	end
end

local function wager(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local lands = Judge.wagerLands()
	if targetRoot then
		turnTo(npc, targetRoot.Position - npc.root.Position, TURN_RATE * 0.6, dt)
	end
	if t >= WG.flip and t < lands then
		-- Hurt enough while the coin is up: he loses the bet.
		if npc.flipHealth - npc.record.health >= WG.breakDamage then
			npc.model:SetAttribute("WagerLost", now)
			setState(npc, "stagger", now)
			return
		end
	end
	if t >= lands then
		if npc.drawn == 0 then
			npc.drawn = 1
			playOnly(npc, { "Draw" })
			setProps(npc)
		end
		-- One shot at each player he can see, quick, one after another.
		local list = playersIn(hallCentre, HALL.leash + 10)
		local due = math.floor((t - lands) / WG.gap) + 1
		local fired = npc.model:GetAttribute("Fired") or 0
		if npc.drawn == 1 then
			npc.model:SetAttribute("Fired", 0)
			fired = 0
			npc.drawn = 2
		end
		while fired < math.min(due, #list) do
			fired += 1
			local player = list[fired]
			local root = livingRoot(player)
			if root then
				local from = npc.root.CFrame:PointToWorldSpace(Judge.PISTOL)
				local gun = { damage = WG.damage, range = 260, bulletSpeed = WG.bulletSpeed, bulletDrop = 0, headshot = 1, weight = "Gunshot" }
				bullet(npc, from, from + (root.Position - from).Unit * 260, gun)
			end
		end
		npc.model:SetAttribute("Fired", fired)
		if t >= lands + #list * WG.gap + WG.recover then
			npc.model:SetAttribute("Fired", nil)
			endMove(npc, now)
		end
	end
end

local function frame(npc: Npc, now: number, dt: number)
	local t = now - npc.stateAt
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	local state = npc.state
	if state == "idle" then
		turnTo(npc, entrance - npc.root.Position, TURN_RATE * 0.3, dt)
	elseif state == "roam" then
		local want = if targetRoot then targetRoot.Position - npc.root.Position else nil
		turnTo(npc, want, TURN_RATE, dt)
	elseif state == "taunt" then
		if targetRoot then
			turnTo(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
		end
		if t >= Judge.TAUNT.duration then
			npc.nextMove = now + NpcStatus.cooldown(npc.model, TAUNT_GAP)
			setState(npc, "roam", now)
		end
	elseif state == "rifle" then
		rifle(npc, now, t, dt, targetRoot)
	elseif state == "quickdraw" then
		quickdraw(npc, now, t, dt, targetRoot)
	elseif state == "stomp" then
		stomp(npc, now, t, dt, targetRoot)
	elseif state == "leash" then
		leashMove(npc, now, t, dt, targetRoot)
	elseif state == "chase" then
		chase(npc, now, t, dt, targetRoot)
	elseif state == "ledger" then
		ledger(npc, now, t, dt, targetRoot)
	elseif state == "heels" then
		heels(npc, now, t, dt, targetRoot)
	elseif state == "starsteel" then
		starsteel(npc, now, t, dt, targetRoot)
	elseif state == "dance" then
		dance(npc, now, t, dt, targetRoot)
	elseif state == "leap" then
		leap(npc, now, t, dt, targetRoot)
	elseif state == "roar" then
		roar(npc, now, t, dt, targetRoot)
	elseif state == "witness" then
		witness(npc, now, t, dt, targetRoot)
	elseif state == "wager" then
		wager(npc, now, t, dt, targetRoot)
	elseif state == "stagger" then
		turnTo(npc, nil, 0, dt)
		if t >= WG.stagger then
			endMove(npc, now)
		end
	elseif state == "fallen" then
		if t >= FALL.kneel then
			setState(npc, "curtain", now)
		end
	elseif state == "curtain" then
		if not npc.moved and t >= FALL.move then
			npc.moved = true
			-- Everyone in the fight into the hall, by the doors, facing the stage; him on the stage.
			local door = hallCentre + Vector3.new(0, 0, HALL.doorZ)
			local spots = spread(door, Vector3.xAxis, Vector3.new(0, 0, -1), #npc.fighters, 7)
			for i, spot in spots do
				spots[i] = inHall(spot, 4)
			end
			warpAll(npc.fighters, spots, hallCentre + Vector3.new(0, 0, HALL.stageZ))
			setPhase(npc, 2)
			standAt(npc, hallCentre + Vector3.new(0, 0, HALL.stageZ), hallCentre + Vector3.new(0, 0, HALL.doorZ))
			setTouchable(npc, false)
		end
		if t >= FALL.black then
			setState(npc, "cutscene", now)
		end
	elseif state == "cutscene" then
		turnTo(npc, flat(Vector3.new(0, 0, 1)), TURN_FAST, dt)
		-- The last shot: he lowers the fiddle and points the bow at them.
		if t >= Judge.CUT.shots[3].from and not npc.playing.FiddlePoint then
			playOnly(npc, { "FiddlePoint" })
		end
		if t >= Judge.CUT.duration then
			setTouchable(npc, true)
			npc.target = pickTarget(npc, HALL.leash)
			npc.lastMove = nil
			setState(npc, "taunt", now)
		end
	elseif state == "beaten" then
		if t >= BEATEN.bow then
			npc.moved = false
			setState(npc, "fade", now)
		end
	elseif state == "fade" then
		if not npc.moved and t >= BEATEN.move then
			npc.moved = true
			local back = centre + flat(entrance - centre).Unit * (ARENA.radius - 10)
			local side = flat(entrance - centre).Unit:Cross(Vector3.yAxis)
			warpAll(npc.fighters, spread(back, side, -flat(entrance - centre).Unit, #npc.fighters, 7), centre)
		end
		if t >= BEATEN.black then
			clearMoveAttributes(npc.model)
			setPhase(npc, 1)
			standAt(npc, centre, entrance)
			npc.model:SetAttribute("Alert", false)
			setState(npc, "gone", now)
			setTouchable(npc, false)
			-- Hidden and out of the way under the sand: nothing at the pond to bump into.
			npc.root.Anchored = true
			npc.model:PivotTo(npc.root.CFrame - Vector3.new(0, 40, 0))
			for _, part in npc.model:GetDescendants() do
				if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
					part:SetAttribute("WasShown", part.Transparency)
					part.Transparency = 1
				end
			end
			local generation = npc.generation
			task.delay(ARENA.respawn, function()
				if npc.generation ~= generation or npc.state ~= "gone" then
					return
				end
				for _, part in npc.model:GetDescendants() do
					if part:IsA("BasePart") and part:GetAttribute("WasShown") ~= nil then
						part.Transparency = part:GetAttribute("WasShown") :: number
						part:SetAttribute("WasShown", nil)
					end
				end
				reset(npc, clock())
			end)
		end
	end
end

-- No move under way to end, or the change-over between the halves (never cut short).
local NOT_INTERRUPTED = {
	idle = true, roam = true, taunt = true, stagger = true,
	fallen = true, curtain = true, cutscene = true, beaten = true, fade = true, gone = true,
}

-- A stun lands: the move under way ends as a move does, so none of its hits
-- still to come lands; setState stops its clips and any leap's push.
local function interrupt(npc: Npc, now: number)
	if NOT_INTERRUPTED[npc.state] then
		return
	end
	endMove(npc, now)
end

-- Things in flight, rings on the floor ---------------------------------------------

local function landFlights(now: number)
	for i = #flights, 1, -1 do
		local flight = flights[i]
		if now >= flight.lands then
			table.remove(flights, i)
			for _, player in playersNear(flight.to, ST.radius) do
				hurt(player, ST.damage)
				local root = livingRoot(player)
				if root then
					local out = flat(root.Position - flight.to)
					knock(player, (if out.Magnitude > 0.1 then out.Unit else Vector3.new(1, 0, 0)) * ST.throw)
				end
			end
			-- It lands as a rock: cover for a while.
			local shard = addCover("Starsteel" .. flight.seed, flight.to + Vector3.new(0, ST.shard * 0.4, 0), flight.seed, ST.shard, true)
			shard.expires = now + ST.shardFor
		end
	end
end

local function spreadRings(now: number)
	for i = #rings, 1, -1 do
		local ring = rings[i]
		local p = ring.p or D
		local radius = (now - ring.at) * p.speed
		if radius > p.reach then
			table.remove(rings, i)
			continue
		end
		if radius < 0 then
			continue
		end
		for _, player in Players:GetPlayers() do
			if ring.resolved[player] then
				continue
			end
			local root = livingRoot(player)
			if root == nil then
				continue
			end
			local d = flat(root.Position - ring.origin).Magnitude
			if d < radius - p.band then
				ring.resolved[player] = true -- it went by
			elseif math.abs(d - radius) <= p.band / 2 then
				if rootLift(root, ring.origin.Y) < p.clear and math.abs(root.Position.Y - ring.origin.Y) < 14 then
					ring.resolved[player] = true
					hurt(player, p.damage)
					local out = flat(root.Position - ring.origin)
					knock(player, (if out.Magnitude > 0.1 then out.Unit else Vector3.new(0, 0, 1)) * p.throw)
				end
			end
		end
	end
end

-- Building ---------------------------------------------------------------------------

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function disc(parent: Instance, name: string, width: number, at: Vector3, color: Color3, material: Enum.Material?): BasePart
	local p = part(parent, name, Vector3.new(0.2, width, width), CFrame.new(at) * CFrame.Angles(0, 0, math.pi / 2), color, material)
	p.Shape = Enum.PartType.Cylinder
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

-- The water hole: sand, the pond with a muddy rim and reeds, a dead tree, the
-- fallen starsteel in the wash, and the rocks.
local function buildArena()
	local y = centre.Y
	disc(folder, "ArenaRim", ARENA.radius * 2 + 12, Vector3.new(centre.X, y + 0.08, centre.Z), Color3.fromRGB(150, 108, 70))
	disc(folder, "ArenaSand", ARENA.radius * 2 + 6, Vector3.new(centre.X, y + 0.1, centre.Z), Color3.fromRGB(204, 168, 116))
	local pond = centre + ARENA.pond.at
	disc(folder, "PondMud", ARENA.pond.radius * 2 + 7, Vector3.new(pond.X, y + 0.12, pond.Z), Color3.fromRGB(112, 86, 62))
	local water = disc(folder, "PondWater", ARENA.pond.radius * 2, Vector3.new(pond.X, y + 0.16, pond.Z), Color3.fromRGB(58, 96, 104), Enum.Material.Glass)
	water.Transparency = 0.15
	water.Reflectance = 0.15
	for i = 1, 14 do
		local a = i / 14 * math.pi * 2 + roll:NextNumber(-0.15, 0.15)
		local at = pond + Judge.dirOf(a) * (ARENA.pond.radius + roll:NextNumber(0.5, 3))
		local h = roll:NextNumber(2.5, 5)
		local reed = part(folder, "Reed", Vector3.new(0.35, h, 0.35), CFrame.new(at.X, y + h / 2, at.Z) * CFrame.Angles(roll:NextNumber(-0.2, 0.2), 0, roll:NextNumber(-0.2, 0.2)), Color3.fromRGB(122, 128, 70))
		reed.CanCollide = false
		reed.CanQuery = false
	end
	-- The dead tree by the water.
	local tree = pond + Vector3.new(-ARENA.pond.radius - 6, 0, -4)
	local trunkColor = Color3.fromRGB(92, 74, 58)
	part(folder, "TreeTrunk", Vector3.new(2.2, 14, 2.2), CFrame.new(tree.X, y + 7, tree.Z) * CFrame.Angles(0, 0, 0.08), trunkColor, Enum.Material.Wood)
	part(folder, "TreeBranch", Vector3.new(1.2, 8, 1.2), CFrame.new(tree.X + 2.6, y + 15, tree.Z) * CFrame.Angles(0, 0, -0.7), trunkColor, Enum.Material.Wood)
	part(folder, "TreeBranch", Vector3.new(1.0, 6, 1.0), CFrame.new(tree.X - 2.2, y + 13, tree.Z + 0.8) * CFrame.Angles(0.2, 0, 0.8), trunkColor, Enum.Material.Wood)
	-- The fallen starsteel, half buried at the edge: where his throws come from.
	local star = centre + Judge.dirOf(math.rad(110)) * (ARENA.radius - 6)
	local meteor = Boulder.build(777, true, 6.5)
	meteor.Name = "FallenStarsteel"
	for _, item in meteor:GetDescendants() do
		if item:IsA("BasePart") then
			item.Color = Color3.fromRGB(46, 48, 60)
			item.Material = Enum.Material.Slate
			item.Anchored = true
		end
	end
	meteor:PivotTo(CFrame.new(star.X, y + 2.5, star.Z) * CFrame.Angles(0.3, 0.8, 0.1))
	meteor:SetAttribute("Starsteel", true)
	meteor.Parent = folder
	-- The rocks, each a fixed place: the same layout every time.
	local towards = flat(entrance - centre)
	local base = if towards.Magnitude > 1e-3 then Judge.bearing(towards) else 0
	for i, place in Judge.COVER.places do
		local at = centre + Judge.dirOf(base + math.rad(place[1])) * place[2]
		if flat(at - pond).Magnitude < ARENA.pond.radius + Judge.COVER.radius + 2 then
			at = pond + flat(at - pond).Unit * (ARENA.pond.radius + Judge.COVER.radius + 3)
		end
		addCover("Cover" .. i, Vector3.new(at.X, y + Judge.COVER.radius * 0.45, at.Z), 4100 + i * 17, Judge.COVER.radius, false)
	end
end

-- The hall: plank floor, panelled walls with dark windows, a low stage at the
-- far end, pillars to hide behind, hanging lamps. Sealed.
local function buildHall()
	hallModel = Instance.new("Model")
	hallModel.Name = "JudgeHall"
	hallModel.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local c = hallCentre
	local w, l, h = HALL.width, HALL.length, HALL.height
	local wood = Color3.fromRGB(116, 82, 54)
	local dark = Color3.fromRGB(74, 52, 36)
	part(hallModel, "Floor", Vector3.new(w + 6, 2, l + 6), CFrame.new(c - Vector3.new(0, 1, 0)), Color3.fromRGB(132, 94, 60), Enum.Material.WoodPlanks)
	part(hallModel, "Ceiling", Vector3.new(w + 6, 2, l + 6), CFrame.new(c + Vector3.new(0, h + 1, 0)), dark, Enum.Material.WoodPlanks)
	for _, side in { { Vector3.new(w / 2 + 1.5, h / 2, 0), Vector3.new(3, h, l + 6) }, { Vector3.new(-w / 2 - 1.5, h / 2, 0), Vector3.new(3, h, l + 6) }, { Vector3.new(0, h / 2, l / 2 + 1.5), Vector3.new(w + 6, h, 3) }, { Vector3.new(0, h / 2, -l / 2 - 1.5), Vector3.new(w + 6, h, 3) } } do
		part(hallModel, "Wall", side[2], CFrame.new(c + side[1]), wood, Enum.Material.Wood)
	end
	-- Wainscot and dark windows along the long walls.
	for _, sx in { -1, 1 } do
		part(hallModel, "Wainscot", Vector3.new(0.6, 6, l), CFrame.new(c + Vector3.new(sx * (w / 2 - 0.3), 3, 0)), dark, Enum.Material.Wood)
		for k = -2, 2 do
			local win = part(hallModel, "Window", Vector3.new(0.4, 14, 9), CFrame.new(c + Vector3.new(sx * (w / 2 - 0.2), 20, k * 20)), Color3.fromRGB(22, 26, 40), Enum.Material.Glass)
			win.CanCollide = false
			part(hallModel, "WindowFrame", Vector3.new(0.5, 15, 1), CFrame.new(c + Vector3.new(sx * (w / 2 - 0.25), 20, k * 20)), dark, Enum.Material.Wood).CanCollide = false
		end
	end
	-- The stage and its rug.
	local stage = c + Vector3.new(0, 0, HALL.stageZ - 6)
	part(hallModel, "Stage", Vector3.new(46, 0.8, 22), CFrame.new(stage + Vector3.new(0, 0.4, 0)), Color3.fromRGB(96, 64, 42), Enum.Material.WoodPlanks)
	local rug = part(hallModel, "Rug", Vector3.new(34, 0.1, 30), CFrame.new(c + Vector3.new(0, 0.05, 6)), Color3.fromRGB(112, 40, 34), Enum.Material.Fabric)
	rug.CanCollide = false
	-- Doors at the near end (closed).
	for _, sx in { -1, 1 } do
		part(hallModel, "Door", Vector3.new(7, 14, 0.6), CFrame.new(c + Vector3.new(sx * 3.6, 7, l / 2 - 0.3)), dark, Enum.Material.Wood)
	end
	-- Benches along the long walls.
	for _, sx in { -1, 1 } do
		for k = -1, 1 do
			part(hallModel, "Bench", Vector3.new(3, 2.4, 14), CFrame.new(c + Vector3.new(sx * (w / 2 - 4), 1.2, k * 30)), dark, Enum.Material.Wood)
		end
	end
	-- Pillars: cover from the quick-draw.
	local pillars = Instance.new("Model")
	pillars.Name = "Pillars"
	for _, xz in HALL.pillars do
		local at = c + Vector3.new(xz[1], HALL.pillarSize.Y / 2, xz[2])
		part(pillars, "Pillar", HALL.pillarSize, CFrame.new(at), Color3.fromRGB(102, 72, 48), Enum.Material.Wood)
		part(pillars, "PillarBase", Vector3.new(8, 2, 8), CFrame.new(c + Vector3.new(xz[1], 1, xz[2])), dark, Enum.Material.Wood)
	end
	pillars.Parent = hallModel
	-- Lamps on chains.
	for _, xz in HALL.lamps do
		local at = c + Vector3.new(xz[1], h - 9, xz[2])
		local chain = part(hallModel, "Chain", Vector3.new(0.3, 8, 0.3), CFrame.new(at + Vector3.new(0, 5, 0)), Color3.fromRGB(40, 36, 32), Enum.Material.Metal)
		chain.CanCollide = false
		chain.CanQuery = false -- not ground, not cover
		local lamp = part(hallModel, "Lamp", Vector3.new(2.4, 2.8, 2.4), CFrame.new(at), Color3.fromRGB(255, 196, 120), Enum.Material.Neon)
		lamp.CanCollide = false
		lamp.CanQuery = false
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 186, 120)
		light.Range = 48
		light.Brightness = 1.8
		light.Shadows = true
		light.Parent = lamp
	end
	hallModel:SetAttribute("JudgeHall", true)
	hallModel.Parent = folder
end

-- His props, built at R6 size on the body parts before it is scaled: the
-- rifle (in the right hand, and slung on the back), the ledger (left hand),
-- the fiddle (under the chin) and its bow (right hand), the pistol.
local function buildProps(npc: Npc, model: Model)
	local rightArm = model:FindFirstChild("Right Arm") :: BasePart
	local leftArm = model:FindFirstChild("Left Arm") :: BasePart
	local torso = model:FindFirstChild("Torso") :: BasePart
	local function piece(list: { BasePart }, on: BasePart, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Name = "Prop"
		p.Size = size
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		if shape then
			p.Shape = shape
		end
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CFrame = on.CFrame * offset
		local weld = Instance.new("Weld")
		weld.Part0 = on
		weld.Part1 = p
		weld.C0 = offset
		weld.Parent = p
		p.Parent = model
		table.insert(list, p)
		return p
	end
	local steel = Color3.fromRGB(52, 54, 58)
	local silver = Color3.fromRGB(200, 204, 206) -- German-silver mounts
	local stock = Color3.fromRGB(104, 62, 36)
	-- A rifle along the arm, butt toward the shoulder, the barrel past the hand.
	local function rifleOn(list: { BasePart }, on: BasePart, base: CFrame)
		piece(list, on, Vector3.new(0.16, 2.4, 0.16), base * CFrame.new(0, -1.6, 0), steel, Enum.Material.Metal) -- barrel
		piece(list, on, Vector3.new(0.26, 1.5, 0.32), base * CFrame.new(0, -0.55, 0.04), stock, Enum.Material.Wood) -- fore-end
		piece(list, on, Vector3.new(0.3, 0.9, 0.5), base * CFrame.new(0, 0.55, 0.12), stock, Enum.Material.Wood) -- butt
		for _, y in { -0.1, -1.1, -2.2 } do
			piece(list, on, Vector3.new(0.3, 0.08, 0.36), base * CFrame.new(0, y, 0.02), silver, Enum.Material.Metal) -- bands
		end
		piece(list, on, Vector3.new(0.28, 0.12, 0.34), base * CFrame.new(0, 1.0, 0.12), silver, Enum.Material.Metal) -- butt plate
	end
	npc.props.RifleHand = {}
	rifleOn(npc.props.RifleHand, rightArm, CFrame.new(-0.45, -0.2, -0.1))
	npc.props.RifleBack = {}
	rifleOn(npc.props.RifleBack, torso, CFrame.new(0, 0.1, 0.62) * CFrame.Angles(0, 0, math.rad(35)))
	-- The ledger: red leather, open, cream pages.
	npc.props.LedgerHand = {}
	piece(npc.props.LedgerHand, leftArm, Vector3.new(0.95, 0.1, 0.72), CFrame.new(0.05, -1.1, -0.3) * CFrame.Angles(math.rad(-20), 0, 0), Color3.fromRGB(98, 46, 32), Enum.Material.Fabric)
	piece(npc.props.LedgerHand, leftArm, Vector3.new(0.88, 0.06, 0.66), CFrame.new(0.05, -1.05, -0.3) * CFrame.Angles(math.rad(-20), 0, 0), Color3.fromRGB(226, 208, 170))
	-- The fiddle under his chin on the left, neck out toward the left hand.
	npc.props.Fiddle = {}
	local fid = CFrame.new(-0.55, 0.95, -0.55) * CFrame.Angles(0, math.rad(-40), math.rad(12))
	piece(npc.props.Fiddle, torso, Vector3.new(0.75, 0.22, 1.1), fid, Color3.fromRGB(150, 74, 36), Enum.Material.Wood) -- body
	piece(npc.props.Fiddle, torso, Vector3.new(0.14, 0.14, 0.9), fid * CFrame.new(0, 0.04, -0.95), Color3.fromRGB(34, 26, 22), Enum.Material.Wood) -- neck
	piece(npc.props.Fiddle, torso, Vector3.new(0.18, 0.2, 0.22), fid * CFrame.new(0, 0.04, -1.45), Color3.fromRGB(60, 40, 28), Enum.Material.Wood) -- scroll
	-- The bow in the right hand.
	npc.props.Bow = {}
	piece(npc.props.Bow, rightArm, Vector3.new(0.06, 0.06, 2.2), CFrame.new(-0.2, -1.05, -0.6), Color3.fromRGB(70, 46, 30), Enum.Material.Wood)
	piece(npc.props.Bow, rightArm, Vector3.new(0.02, 0.1, 2.1), CFrame.new(-0.2, -1.12, -0.6), Color3.fromRGB(236, 230, 214))
	-- The pistol, out for the quick-draw.
	npc.props.Pistol = {}
	piece(npc.props.Pistol, rightArm, Vector3.new(0.18, 0.75, 0.22), CFrame.new(0, -1.45, -0.05), steel, Enum.Material.Metal)
	piece(npc.props.Pistol, rightArm, Vector3.new(0.2, 0.32, 0.4), CFrame.new(0, -1.0, 0.05), stock, Enum.Material.Wood)
	for _, list in npc.props do
		for _, p in list do
			p:SetAttribute("Shown", p.Transparency)
			p.Transparency = 1
		end
	end
end

-- The Blender pieces (MonsterArt.judge, places in JudgeMesh) on the R6 body,
-- at R6 size. Returns the custom head, if it is there. The fiddle and the
-- bow meshes take the place of the block props (npc.props); the bow turns
-- on its own Motor6D, "JudgeBow", which the fiddle clips pose so it strokes
-- across the strings. Outfit pieces go to npc.outfit (setOutfit).
local function dress(npc: Npc, model: Model): BasePart?
	local art = ReplicatedStorage:FindFirstChild("Art")
	local source = art and art:FindFirstChild("judge")
	if source == nil then
		return nil
	end
	local plain = model:FindFirstChild("Head") :: BasePart?
	local head: BasePart? = nil
	local made: { [string]: MeshPart } = {}
	local meshProps: { [string]: { BasePart } } = {}
	-- His elbows and knees (2026-12-03): an invisible part centred on each
	-- bend, on its own Motor6D from the R6 limb. The clips pose it by its
	-- name; the forearm and shin pieces below are welded to it.
	for _, joint in JudgeMesh.joints do
		local limb = model:FindFirstChild(joint.from)
		if limb == nil or not limb:IsA("BasePart") or model:FindFirstChild(joint.part) then
			continue
		end
		local bend = Instance.new("Part")
		bend.Name = joint.part
		bend.Size = Vector3.new(0.2, 0.2, 0.2)
		bend.Transparency = 1
		bend.Anchored = false
		bend.CanCollide = false
		bend.CanQuery = false
		bend.CanTouch = false
		bend.Massless = true
		bend.CastShadow = false
		bend.CFrame = limb.CFrame * joint.c0
		local motor = Instance.new("Motor6D")
		motor.Name = joint.part
		motor.Part0 = limb
		motor.Part1 = bend
		motor.C0 = joint.c0
		motor.Parent = limb
		bend.Parent = model
	end
	for name, place in JudgeMesh.pieces do
		local mesh = source:FindFirstChild(name)
		local on = model:FindFirstChild(place.part)
		if mesh == nil or on == nil or not mesh:IsA("MeshPart") or not on:IsA("BasePart") then
			continue
		end
		local p = mesh:Clone() :: MeshPart
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CastShadow = true
		p.Size = place.size
		p.Color = Color3.fromRGB(place.color[1], place.color[2], place.color[3])
		if place.texture == "face" then
			p.TextureID = "rbxassetid://" .. JudgeArt.faces.calm
		elseif place.texture == "ears" then
			p.TextureID = "rbxassetid://" .. JudgeArt.ears
		end
		p.CFrame = on.CFrame * place.cframe
		local weld = Instance.new("Weld")
		weld.Part0 = on
		weld.Part1 = p
		weld.C0 = place.cframe
		weld.Parent = p
		-- Never "Head": the Humanoid's own head keeps that name.
		p.Name = if name == "Head" then "JudgeHead" else name
		p.Parent = model
		made[name] = p
		if name == "Head" then
			head = p
		end
		if place.prop then
			meshProps[place.prop] = meshProps[place.prop] or {}
			table.insert(meshProps[place.prop], p)
			p:SetAttribute("Shown", 0)
			p.Transparency = 1
		end
		if place.outfit then
			table.insert(npc.outfit[place.outfit], p)
			if place.outfit == 2 then
				p.Transparency = 1
			end
		end
	end
	for prop, list in meshProps do
		for _, old in npc.props[prop] or {} do
			old:Destroy()
		end
		npc.props[prop] = list
	end
	-- The bow on its joint in the right hand; its other pieces ride the stick.
	-- The joint is on the forearm (JudgeMesh.bow.c0 is from it), so the bow
	-- stays in his fist when the elbow bends.
	local bow = JudgeMesh.bow
	local stick = made[bow.piece]
	local arm = model:FindFirstChild("JudgeRightForearm")
	if stick and arm and arm:IsA("BasePart") then
		local stickPlace = JudgeMesh.pieces[bow.piece].cframe
		local old = stick:FindFirstChildOfClass("Weld")
		if old then
			old:Destroy()
		end
		stick.Name = "JudgeBow" -- the clips' pose of this name turns it
		local motor = Instance.new("Motor6D")
		motor.Name = "JudgeBow"
		motor.Part0 = arm
		motor.Part1 = stick
		motor.C0 = bow.c0
		motor.C1 = stickPlace:Inverse() * bow.c0
		motor.Parent = arm
		for name, place in JudgeMesh.pieces do
			local piece = made[name]
			if place.prop == "Bow" and piece and piece ~= stick then
				local weld = piece:FindFirstChildOfClass("Weld")
				if weld then
					weld.Part0 = stick
					weld.C0 = stickPlace:Inverse() * place.cframe
				end
			end
		end
	end
	if head and plain then
		-- The plain R6 head and its face give way to his.
		plain.Transparency = 1
		for _, item in plain:GetChildren() do
			if item:IsA("Decal") then
				item:Destroy()
			end
		end
	end
	return head
end

-- What carries him across in the leap (the wolves' pounce, Npc/Canines):
-- a push along the ground only, gravity does the arc. He is heavy (the
-- scaled R6 body), so the force limit is high.
local function makePush(root: BasePart): LinearVelocity
	local attachment = Instance.new("Attachment")
	attachment.Name = "LeapAttachment"
	attachment.Parent = root
	local push = Instance.new("LinearVelocity")
	push.Name = "LeapPush"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	push.ForceLimitsEnabled = true
	push.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	push.MaxAxesForce = Vector3.new(1e8, 0, 1e8)
	push.Enabled = false
	push.Parent = root
	return push
end

local function build()
	local row = NpcTypes[Judge.NPC_TYPE]
	local description = Instance.new("HumanoidDescription")
	for _, name in { "HeadColor", "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" } do
		(description :: any)[name] = SKIN
	end
	-- Building the rig downloads parts and can fail: try a few times.
	local model: Model? = nil
	for attempt = 1, 5 do
		local ok, made = pcall(function()
			return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R6)
		end)
		if ok and made then
			model = made
			break
		end
		warn("[Judge] his body did not build (try " .. attempt .. "): " .. tostring(made))
		task.wait(2 * attempt)
	end
	if model == nil then
		return
	end
	model.Name = row.name
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.AutoRotate = false
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	for _, item in model:GetChildren() do
		if item:IsA("BasePart") then
			item.CanQuery = false
			item.CanTouch = false
		end
	end

	local now = clock()
	local npc: Npc = {
		model = model,
		humanoid = humanoid,
		root = root,
		animator = animator,
		record = nil,
		head = nil,
		phase = 1,
		state = "idle",
		stateAt = now,
		target = nil,
		nextThink = now,
		nextMove = now,
		lastMove = nil,
		calmSince = now,
		emptySince = nil,
		enraged = false,
		hit = {},
		circle = 1,
		aimAt = nil,
		aimSentAt = -math.huge,
		shots = 0,
		rock = nil,
		markAt = nil,
		snapped = false,
		grabDir = nil,
		lunging = false,
		thrown = false,
		rings = 0,
		accused = nil,
		lanes = {},
		flipHealth = 0,
		drawn = 0,
		fighters = {},
		moved = false,
		generation = 0,
		tracks = {},
		playing = {},
		props = {},
		face = nil,
		outfit = { {}, {} },
		push = makePush(root),
		leapTo = nil,
		leaping = false,
		landed = false,
		roarPending = false,
		roared = false,
		stepAt = -math.huge,
		moveEnraged = false,
		heading = nil,
		running = false,
		caught = false,
		stopAt = nil,
		lassoTo = nil,
		lassoBlocked = false,
		lassoLanded = false,
		leashed = nil,
		hurtBy = {},
		stompReady = now,
		crowdedSince = nil,
		fanFor = 0,
		fanRoot = nil,
		status = NpcStatus.new(),
	}

	buildProps(npc, model)
	local head = dress(npc, model)
	if head then
		npc.head = head
		-- Under the trousers (the feet are his own) and the sleeves (the fists are).
		for _, name in { "Left Leg", "Right Leg", "Left Arm", "Right Arm" } do
			local limb = model:FindFirstChild(name) :: BasePart?
			if limb then
				limb.Transparency = 1
			end
		end
	end
	model:ScaleTo(S)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- every device needs him for the bar and the cut scene
	model.Parent = folder

	npc.record = services.Entities.add(model, {
		type = Judge.NPC_TYPE,
		maxHealth = row.health,
		shapes = Judge.HITBOXES,
		-- The first half ends at zero health too; only the hall's is the kill.
		finalDeath = function()
			return npc.phase == 2
		end,
		onDeath = function(record)
			if npc.phase == 1 then
				fall(npc)
			else
				beaten(npc)
			end
		end,
		-- Who is hurting him (THREAT): he goes after them.
		onHit = function(record, _, amount)
			local shooter = record.lastHitBy -- DamageChain sets it just before
			if shooter then
				table.insert(npc.hurtBy, { player = shooter, amount = amount, at = clock() })
				if #npc.hurtBy > 400 then
					table.remove(npc.hurtBy, 1) -- pickTarget drops old ones; this only caps a flood
				end
			end
		end,
	})
	if npc.record == nil then
		model:Destroy()
		return
	end
	model:SetAttribute("Phase", 1)
	model:SetAttribute("Arena", centre)
	model:SetAttribute("Hall", hallCentre)
	model:SetAttribute("Enraged", false)
	model:SetAttribute("Alert", false)
	standAt(npc, centre, entrance)
	setState(npc, "idle", now)
	CollectionService:AddTag(model, Judge.TAG)
	boss = npc
	-- Start every clip downloading now: a clip's Length is 0 until it has.
	for name in JudgeArt.clips do
		track(npc, name)
	end
end

function Fight.init(registry)
	services = registry
end

function Fight.start()
	folder = Instance.new("Folder")
	folder.Name = "Judge"
	folder.Parent = Workspace
	centre = HomeGround.centre(HOME)
	entrance = HomeGround.approach(HOME)
	hallCentre = Judge.hallCentre(centre)
	buildArena()
	buildHall()
	-- Rocks built before the Blender boulders loaded get them when they do.
	task.spawn(function()
		local art = ReplicatedStorage:WaitForChild("Art", 60)
		if art and art:WaitForChild("boulder", 60) then
			for _, cover in covers do
				dressCover(cover)
			end
		end
	end)

	task.spawn(function()
		-- His meshes load as the server starts (ArtService); build him once
		-- they are there, or plain after a while.
		local waited = 0
		while waited < ART_WAIT do
			local art = ReplicatedStorage:FindFirstChild("Art")
			if art and art:FindFirstChild("judge") then
				break
			end
			waited += task.wait(0.5)
		end
		build()
	end)

	RunService.Heartbeat:Connect(function(dt)
		local now = clock()
		tendCover(now)
		landFlights(now)
		spreadRings(now)
		local npc = boss
		if npc == nil or npc.state == "gone" or npc.model.Parent == nil then
			return
		end
		local stunned, landed = NpcStatus.step(npc.status, npc.model, npc.root, npc.push)
		if landed then
			interrupt(npc, now)
		end
		if not stunned then
			if now >= npc.nextThink then
				npc.nextThink = now + THINK
				think(npc, now)
			end
			frame(npc, now, dt)
		end
		baseClips(npc) -- held still, he settles into the idle
		-- Only his walk is slowed: a move (the chase, the heels lunge) keeps the speed its timeline needs.
		if stunned or npc.state == "roam" then
			NpcStatus.scaleWalk(npc.status, npc.model, npc.humanoid)
		end
	end)
end

return Fight
