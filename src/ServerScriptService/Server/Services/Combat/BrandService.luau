--[[
	BrandService (server)
	The damage of a Brand, the ultimate (Shared.Tables.Brands), for players
	and for NPCs that use one.

	Architecture: A shot is fired.
	Flow: Shared.Movement.Brand (simulation) -> BrandService -> DamageChain
	Network: sends Results "brandShot" (which targets each shot reached)

	Whether and when a player's Brand goes off is decided in
	Shared.Movement.Brand, inside the simulation, from the player's own Brand
	input: the server's run of it is the truth, so nothing here is asked for
	by a client. An NPC's goes off when its own service says so (Gunslingers
	calls Movement.Brand.start). Either way this service watches the
	BrandStart attribute and, for Dust Devil, deals every shot of the spin as
	it comes due:

	  - everyone within the Brand's radius of the shooter, with nothing solid
	    between them, is hit by every shot (user, 2026-11-30: "everyone in the
	    radius would get hit"). No aim, no falloff, no headshots. The radius
	    is measured across the ground, the same circle clients draw as the
	    border, and reaches 14 studs up and down.
	  - NPCs (Entities) go through DamageChain like any hit, so they get the
	    numbers, flashes and health bars. The last shot lands with the
	    Brand's `finisher` weight. An NPC shooter never hits itself.
	  - players lose health directly. A player's Brand hits other players if
	    the Brand says so (Brands.hitsPlayers): there are no PvP zone rules
	    yet, so that is the one thing in the game that lets a player hurt a
	    player, anywhere. An NPC's Brand always hits players, like its
	    bullets. Players get no hit feedback yet (they aren't Entities records).
	  - damage and radius grow with the shooter's power: the "Power" number
	    attribute, on the Player for a player and on the model for an NPC
	    (Brands.scaled). This service sets a player's to 1 on joining;
	    nothing raises it yet. An NPC's damage is also multiplied by the
	    `scale` it registered with.

	Deadeye (a beam Brand) instead deals one beam, during its "fire" phase:
	  - the beam starts at the shooter (BEAM_FROM, beside the kneeling
	    shooter's rifle) and runs level along the yaw it began with
	    (Movement.Brand.aim), Brands.scaled radius studs, or less: it stops at
	    the first solid thing (characters, NPCs and hitboxes don't stop it).
	  - everyone whose body's middle comes within width/2 studs of that line,
	    any time during the phase, is hit once with the full damage, with the
	    finisher weight. Same player rules as Dust Devil. Clients draw the
	    same beam from the same attributes and raycast, so nothing is sent.

	Hailstorm (a barrage Brand) instead rains its rounds down, each as it
	lands (Movement.Brand.rounds: when and where, the same arithmetic clients
	draw from, so nothing is sent):
	  - each round hits everyone within the Brand's `splash` studs of where
	    it lands (across the ground, and up to SPLASH_TALL studs above or
	    below it) for its `damage`, never the shooter; no line of sight (it
	    falls from the sky). The last round lands with the finisher weight.
	  - one target takes at most `cap` from one use (scaled with power like
	    the damage), so the storm can't one-shot.
	  - the rain keeps falling after the shooter can move again; rounds still
	    in the air when the shooter is knocked out never land.

	The 2026-12-01 Legendaries, each from the same clock arithmetic clients
	draw from (Movement.Brand), so nothing is sent except Dead Man's Hand's
	marks:
	  - Ghost Train: everyone in the track (width/2 of the aim's line) whose
	    spot the locomotive's nose has reached is hit once, finisher weight,
	    and thrown ahead and up (NPCs). Walls don't stop it.
	  - Roundup: as the loop lands, everyone inside it is caught: a little
	    damage, then an AlignPosition drags each NPC into a bundle at the
	    middle, holds it, hauls it up and slams it down (the damage, finisher
	    weight). Players caught take the damage but aren't moved. Every NPC
	    caught carries the "Roped" attribute while tied.
	  - Dead Man's Hand: up to `cards` targets in the domain, nearest first,
	    picked as the cards leave the hand and sent (Results "brandMarks"),
	    then each card's shot hurts its target and splashes those near it.
	  - Sheriff's Star: every `tick` the star cuts everyone within reach of
	    it, up to `cap` per target; grinding, it drags NPCs in.
	  - Flash Draw: as the dash ends, everyone within width/2 of the line
	    the body really ran is marked; cutAt seconds later they are all hit
	    at once (finisher weight) and NPCs are popped up.
	  - Gun Kata: as the body vanishes, who each jump shoots is picked
	    (nearest first within reach, round again if there are fewer) and
	    sent (Results "brandKata"); each jump's shot hurts its target, and
	    on the holster click everyone shot takes clickDamage.
	  - Iron Deputy: every shotEvery while it stands, the nearest target it
	    can see within reach takes a shot (Results "brandTurret").
	  - Powder Keg: at the shot, everyone within reach of the keg takes the
	    blast (less toward the edge) and NPCs are thrown out and up.
	  - Curtain Call: at each of the four shots, the target nearest the aim
	    line in the cone that the rifle can see is hit (Results
	    "brandSnipe"); the last crits and throws NPCs back.
	  - Collateral Damage: at the shot, where the slug stops is worked out
	    and sent (Results "brandSlug"); when it gets there the first target
	    takes the slug and everyone in the cone past it the burst.
	  - High Noon: the foe in the sights is called out (Results "brandDuel")
	    and, an NPC, held until the draw, when it takes the shot.
	  - Ink Brand: as the circle closes NPCs inside are held (Results
	    "brandInk"); as it erupts everyone inside takes the damage.
	  - Ricochet: the bolt's whole run is worked out as it leaves (Results
	    "brandRicochet"), and each foe is hit as it gets there.
	  - The ranged Wild West set lands on BrandTarget: Buzzard Circle's dives
	    (Results "brandBuzzard" says who each takes), Hot Iron's slam and
	    burns, Black Gold's held oil and its ignition and burning rain,
	    Telegraph Line's Morse pulses and STOP (Results "brandTelegraph").
	  - Lights Out: as the dash ends the foe in front is shot and launched
	    (Results "brandLightsOut"); its line bowls through whoever is on it.

	  BrandService.addNpc(model, record, scale)   an NPC model that can use a
	      Brand: its Entities record, and what its damage is multiplied by.
	      The model carries the "Brand" attribute (and "Power", if not 1).
	  BrandService.removeNpc(model)

	Until Brand rolls exist, every player's character is given DEFAULT_BRAND,
	or the Brand of the weapon they took from the weapon stand
	(BrandService.choose, called by WeaponStand; kept through respawns in the
	player's "BrandChoice" attribute).
	In Studio only, a string attribute "DevBrand" on Workspace (a key in
	Tables.Brands, e.g. "Deadeye") is given instead, to every character at
	once and on every respawn; clear it to go back.

	To build:
	  [ ] Brand rolls, ownership and mastery (Inventory, Saves); high noon switches Brands off
	  [ ] PvP zone rules for player targets (DamageChain steps)
	  [ ] A real cooldown and a charge meter instead of the 2-second dev cooldown
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)

local BrandService = {}

BrandService.Needs = { "DamageChain", "Entities", "PlayerHitboxes" }

local DEFAULT_BRAND = "DustDevil"
local CHEST = Vector3.new(0, 0.5, 0) -- shots are measured and sighted from here on the shooter's root
local BODY = Vector3.new(0, -0.9, 0) -- the middle of a target's body hitbox, from its root
-- The radius is measured across the ground, so the border clients draw on
-- the ground at that radius (DustDevilArt) is exactly where the shots stop.
-- A target also has to be within this many studs above or below the shooter.
local TALL = 14

-- Whoever is using a Brand: a player's character, or an NPC's model.
type User = {
	model: Model,
	player: Player?, -- nil for an NPC
	record: any?, -- an NPC's Entities record
	scale: number, -- its damage is multiplied by this
}

local services -- every other service, by name (set in init)
local npcs: { [Model]: User } = {}
-- One per model: the use being dealt out, how many of its shots are done,
-- (a beam) who it has already hit, and (a barrage) its rounds and how much
-- each target has taken.
type Use = {
	started: number,
	fired: number,
	struck: { [any]: boolean },
	rounds: { any }?,
	taken: { [any]: number },
	caught: { any }?, -- Roundup: who the loop caught
	slammed: boolean?,
	done: boolean?,
	pins: { Instance }?, -- High Noon, Ink Brand: the holds on NPCs (BrandPin)
	marks: { any }?, -- Dead Man's Hand: the marked targets; Flash Draw: who the dash passed; Gun Kata: who each jump shoots; Buzzard Circle: dives in the air; Telegraph Line: pulses on the wire
}
local uses: { [Model]: Use } = setmetatable({}, { __mode = "k" }) :: any

-- A barrage round hits up to this many studs above or below where it lands.
local SPLASH_TALL = 8

-- Where a beam's line starts, from the shooter's root, in its aim's frame
-- (right, up, ahead). Measured on the DeadeyeShot clip in Studio: while
-- charging the rifle's muzzle is 0.42 studs right, level with the root and
-- 5.4 studs ahead, so the line runs through it; it starts at the root so a
-- target right in front of the barrel is still hit. DeadeyeArt draws the
-- beam from the rifle's real muzzle along the same aim.
local BEAM_FROM = Vector3.new(0.42, 0, 0)

function BrandService.init(registry)
	services = registry
end

function BrandService.addNpc(model: Model, record: any, scale: number?)
	npcs[model] = { model = model, player = nil, record = record, scale = scale or 1 }
end

function BrandService.removeNpc(model: Model)
	npcs[model] = nil
	uses[model] = nil
end

-- Is there nothing solid between two points? Characters, NPC bodies and
-- hitboxes don't count: one target never shields another.
local function clear(from: Vector3, to: Vector3): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip = services.Entities.bodies()
	for _, character in services.PlayerHitboxes.characters() do
		table.insert(skip, character)
	end
	for _, name in { "Hitboxes", "PlayerHitboxes" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	return Workspace:Raycast(from, to - from, params) == nil
end

-- Is `position` inside the Brand's reach: within `radius` studs of `origin`
-- across the ground, and not more than TALL above or below it?
local function inReach(origin: Vector3, position: Vector3, radius: number): boolean
	local offset = position - origin
	return math.abs(offset.Y) <= TALL and Vector3.new(offset.X, 0, offset.Z).Magnitude <= radius
end

-- One shot of the spin: everyone in range with a clear line is hit.
local function shoot(user: User, root: BasePart, brand: Brands.Brand, shot: number, last: boolean)
	local origin = root.Position + CHEST
	local owner: Instance = user.player or user.model
	local scaled = Brands.scaled(brand, owner:GetAttribute("Power"))
	local damage = scaled.damage * user.scale
	local reached: { Vector3 } = {}

	-- (Entities.within measures in a straight line: a wide net, then the real test.)
	for _, record in services.Entities.within(origin, scaled.radius + TALL) do
		if record == user.record then
			continue -- an NPC's own body
		end
		local point = record.root.CFrame:PointToWorldSpace(BODY)
		if inReach(origin, record.root.Position, scaled.radius) and clear(origin, point) then
			local away = point - origin
			services.DamageChain.hit({
				target = record,
				zone = "Body",
				damage = damage,
				weight = if last then brand.finisher else "Gunshot",
				position = point,
				direction = if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 0, -1),
				shooter = user.player,
			})
			table.insert(reached, point)
		end
	end

	-- Players: an NPC's Brand always reaches them; a player's only if the Brand allows it.
	if user.player == nil or brand.hitsPlayers then
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local otherRoot = character and character:FindFirstChild("HumanoidRootPart")
			if
				other ~= user.player
				and humanoid
				and humanoid.Health > 0
				and otherRoot
				and otherRoot:IsA("BasePart")
				and inReach(origin, otherRoot.Position, scaled.radius)
			then
				local point = otherRoot.CFrame:PointToWorldSpace(BODY)
				if clear(origin, point) then
					humanoid:TakeDamage(damage)
					table.insert(reached, point)
				end
			end
		end
	end

	-- Clients draw the spin's own spray of shots from the model's attributes;
	-- this adds a tracer to each target a shot really reached. A player's
	-- names the player; an NPC's sends its model.
	if #reached > 0 then
		Net.toAll("Results", {
			kind = "brandShot",
			shooter = if user.player then user.player.UserId else nil,
			model = if user.player then nil else user.model,
			shot = shot,
			targets = reached,
		})
	end
end

-- The beam's line this frame: where it starts, which way it runs, and how far
-- (it stops at the first solid thing). Shared arithmetic with DeadeyeArt.
function BrandService.beamLine(root: BasePart, aim: Vector3, reach: number): (Vector3, Vector3, number)
	local right = Vector3.new(-aim.Z, 0, aim.X)
	local from = root.Position + right * BEAM_FROM.X + Vector3.new(0, BEAM_FROM.Y, 0) + aim * BEAM_FROM.Z
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip = services.Entities.bodies()
	for _, character in services.PlayerHitboxes.characters() do
		table.insert(skip, character)
	end
	for _, name in { "Hitboxes", "PlayerHitboxes", "Effects" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	local hit = Workspace:Raycast(from, aim * reach, params)
	return from, aim, if hit then hit.Distance else reach
end

-- How far `point` is from the beam's line (and whether it is along it at all).
local function offBeam(from: Vector3, aim: Vector3, length: number, point: Vector3): number
	local along = (point - from):Dot(aim)
	if along < -2 or along > length then
		return math.huge
	end
	return (point - (from + aim * along)).Magnitude
end

-- A beam Brand's "fire" phase: everyone the beam touches, once each.
local function beam(user: User, root: BasePart, brand: Brands.Brand, struck: { [any]: boolean })
	local owner: Instance = user.player or user.model
	local scaled = Brands.scaled(brand, owner:GetAttribute("Power"))
	local damage = scaled.damage * user.scale
	local half = (brand.width or 6) / 2
	local from, aim, length = BrandService.beamLine(root, Movement.Brand.aim(user.model), scaled.radius)

	for _, record in services.Entities.within(from + aim * (length / 2), length / 2 + half + 4) do
		if record == user.record or struck[record] then
			continue
		end
		local point = record.root.CFrame:PointToWorldSpace(BODY)
		if offBeam(from, aim, length, point) <= half then
			struck[record] = true
			services.DamageChain.hit({
				target = record,
				zone = "Body",
				damage = damage,
				weight = brand.finisher,
				position = point,
				direction = aim,
				shooter = user.player,
			})
		end
	end

	if user.player == nil or brand.hitsPlayers then
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local otherRoot = character and character:FindFirstChild("HumanoidRootPart")
			if
				other ~= user.player
				and not struck[other]
				and humanoid
				and humanoid.Health > 0
				and otherRoot
				and otherRoot:IsA("BasePart")
			then
				local point = otherRoot.CFrame:PointToWorldSpace(BODY)
				if offBeam(from, aim, length, point) <= half then
					struck[other] = true
					humanoid:TakeDamage(damage)
				end
			end
		end
	end
end

-- The ground where a barrage round comes down: looked for from above `at`
-- (bodies and hitboxes don't count), or `at` itself if there is none.
local function groundAt(at: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip = services.Entities.bodies()
	for _, character in services.PlayerHitboxes.characters() do
		table.insert(skip, character)
	end
	for _, name in { "Hitboxes", "PlayerHitboxes", "Effects" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	local hit = Workspace:Raycast(at + Vector3.new(0, 20, 0), Vector3.new(0, -60, 0), params)
	return if hit then hit.Position else at
end

-- One barrage round lands at `at`: everyone within the splash, up to the cap.
local function rainOn(user: User, brand: Brands.Brand, use: Use, at: Vector3, last: boolean)
	local owner: Instance = user.player or user.model
	local scaled = Brands.scaled(brand, owner:GetAttribute("Power"))
	local grown = scaled.damage / brand.damage -- the cap grows with the damage
	local damage = scaled.damage * user.scale
	local cap = (brand.cap or math.huge) * grown * user.scale
	local splash = brand.splash or 5
	local point = groundAt(at)

	local function near(position: Vector3): boolean
		local offset = position - point
		return math.abs(offset.Y) <= SPLASH_TALL and Vector3.new(offset.X, 0, offset.Z).Magnitude <= splash
	end
	-- How much of this round `target` still has room to take.
	local function share(target: any): number
		return math.min(damage, cap - (use.taken[target] or 0))
	end

	for _, record in services.Entities.within(point, splash + SPLASH_TALL) do
		if record == user.record then
			continue -- an NPC's own body
		end
		local amount = share(record)
		if amount > 0 and near(record.root.Position) then
			use.taken[record] = (use.taken[record] or 0) + amount
			services.DamageChain.hit({
				target = record,
				zone = "Body",
				damage = amount,
				weight = if last then brand.finisher else "Gunshot",
				position = record.root.CFrame:PointToWorldSpace(BODY),
				direction = Vector3.new(0, -1, 0),
				shooter = user.player,
			})
		end
	end

	if user.player == nil or brand.hitsPlayers then
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local otherRoot = character and character:FindFirstChild("HumanoidRootPart")
			if
				other ~= user.player
				and humanoid
				and humanoid.Health > 0
				and otherRoot
				and otherRoot:IsA("BasePart")
				and near(otherRoot.Position)
			then
				local amount = share(other)
				if amount > 0 then
					use.taken[other] = (use.taken[other] or 0) + amount
					humanoid:TakeDamage(amount)
				end
			end
		end
	end
end

-- A barrage: every round that has come down since last time.
local function rain(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local model = user.model
	if use.rounds == nil then
		local owner: Instance = user.player or model
		local scale = Brands.scaled(brand, owner:GetAttribute("Power")).radius / brand.radius
		use.rounds = Movement.Brand.rounds(model, scale)
		-- Rounds that should already have landed when this use is first seen
		-- (a knock-out moves BrandStart back to end the use at once) never do.
		for _, round in use.rounds :: { any } do
			if now - started >= round.landsAt then
				use.fired += 1
			end
		end
	end
	local rounds = use.rounds :: { any }
	while use.fired < #rounds and now - started >= rounds[use.fired + 1].landsAt do
		use.fired += 1
		rainOn(user, brand, use, rounds[use.fired].ground, use.fired == #rounds)
	end
end

-- The 2026-12-01 Legendaries -------------------------------------------------

-- Everyone a Brand can hit near `point` (a wide net: `within` studs in a
-- straight line), each as one target: its key (the Entities record, or the
-- Player), its root, and how to hurt it. An NPC shooter never gets itself;
-- a player's Brand reaches other players only if the Brand says so.
type Target = {
	key: any,
	model: Model,
	root: BasePart,
	npc: boolean,
	hurt: (amount: number, weight: string, position: Vector3, direction: Vector3) -> (),
}

local function targetsNear(user: User, brand: Brands.Brand, point: Vector3, within: number): { Target }
	local list: { Target } = {}
	for _, record in services.Entities.within(point, within) do
		if record == user.record or not record.alive then
			continue
		end
		table.insert(list, {
			key = record,
			model = record.model,
			root = record.root,
			npc = true,
			hurt = function(amount, weight, position, direction)
				services.DamageChain.hit({
					target = record,
					zone = "Body",
					damage = amount,
					weight = weight,
					position = position,
					direction = direction,
					shooter = user.player,
				})
			end,
		})
	end
	if user.player == nil or brand.hitsPlayers then
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if
				other ~= user.player
				and character
				and humanoid
				and humanoid.Health > 0
				and root
				and root:IsA("BasePart")
				and (root.Position - point).Magnitude <= within
			then
				table.insert(list, {
					key = other,
					model = character,
					root = root,
					npc = false,
					hurt = function(amount)
						humanoid:TakeDamage(amount)
					end,
				})
			end
		end
	end
	return list
end

local function userAlive(user: User): boolean
	if user.player then
		local humanoid = user.model:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0
	end
	return user.record ~= nil and user.record.alive
end

local function powered(user: User, brand: Brands.Brand): (number, number)
	local owner: Instance = user.player or user.model
	local scaled = Brands.scaled(brand, owner:GetAttribute("Power"))
	return scaled.damage * user.scale, scaled.radius
end

-- Ghost Train: everyone in the track whose spot the nose has reached is hit
-- once and thrown ahead and up. A ghost: walls don't stop it.
local function train(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if elapsed < brand.riseSeconds or elapsed > brand.riseSeconds + (brand.actSeconds or 0) + 0.1 then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil or not userAlive(user) then
		return
	end
	local damage, reach = powered(user, brand)
	local nose = math.min(Movement.Brand.trainNose(brand, elapsed), reach)
	local tail = nose - (brand.trainLength or 30) - 4
	local half = (brand.width or 12) / 2
	local launch = brand.launch or Vector2.new(40, 50)
	local middle = at + aim * (reach / 2)
	for _, target in targetsNear(user, brand, middle, reach / 2 + half + TALL + 4) do
		if use.struck[target.key] then
			continue
		end
		local position = target.root.Position
		local off = position - at
		local along = off:Dot(aim)
		local side = Vector3.new(off.X, 0, off.Z) - aim * along
		if along <= nose and along >= tail and side.Magnitude <= half and math.abs(off.Y) <= TALL then
			use.struck[target.key] = true
			local point = target.root.CFrame:PointToWorldSpace(BODY)
			target.hurt(damage, brand.finisher, point, aim)
			if target.npc and not target.root.Anchored then
				-- thrown off the tracks: ahead, up, and a little to the side it stood on
				local outward = if side.Magnitude > 0.1 then side.Unit else Vector3.zero
				target.root.AssemblyLinearVelocity = aim * launch.X + outward * 12 + Vector3.new(0, launch.Y, 0)
			end
		end
	end
end

-- Roundup: one AlignPosition per caught NPC, moving it where the catch says.
type Caught = { target: Target, from: Vector3, slot: Vector3, attachment: Attachment?, align: AlignPosition? }

local function holdAt(caught: Caught, goal: Vector3)
	if not caught.target.npc or caught.target.root.Anchored or caught.target.root.Parent == nil then
		return
	end
	if caught.align == nil then
		local attachment = Instance.new("Attachment")
		attachment.Name = "RoundupHold"
		attachment.Parent = caught.target.root
		local align = Instance.new("AlignPosition")
		align.Name = "RoundupHold"
		align.Mode = Enum.PositionAlignmentMode.OneAttachment
		align.Attachment0 = attachment
		align.MaxForce = 1e7
		align.MaxVelocity = 400
		align.Responsiveness = 120
		align.Parent = caught.target.root
		-- never outlives the catch, whatever happens to the thrower
		Debris:AddItem(attachment, 4)
		Debris:AddItem(align, 4)
		caught.attachment = attachment
		caught.align = align
	end
	(caught.align :: AlignPosition).Position = goal
end

local function letGo(use: Use)
	for _, caught in (use.caught or {}) :: { Caught } do
		if caught.align then
			caught.align:Destroy()
			caught.align = nil
		end
		if caught.attachment then
			caught.attachment:Destroy()
			caught.attachment = nil
		end
		if caught.target.model.Parent then
			caught.target.model:SetAttribute("Roped", nil)
		end
	end
end

local function lasso(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	local stage, u = Movement.Brand.lassoStage(brand, elapsed)
	if stage == nil or stage == "swing" or stage == "flying" then
		if use.caught and stage == nil and not use.done then
			use.done = true
			letGo(use)
		end
		return
	end
	if use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil then
		return
	end
	if not userAlive(user) then
		-- the rope goes slack: everyone caught drops where they are
		use.done = true
		letGo(use)
		return
	end
	local damage, reach = powered(user, brand)
	local centre = groundAt(Movement.Brand.loopCentre(brand, at, aim))

	if use.caught == nil then
		-- The loop lands: everyone inside it is caught.
		local caught: { Caught } = {}
		for _, target in targetsNear(user, brand, centre, reach + TALL) do
			local off = target.root.Position - centre
			if Vector3.new(off.X, 0, off.Z).Magnitude <= reach and math.abs(off.Y) <= TALL then
				table.insert(caught, { target = target, from = target.root.Position, slot = Vector3.zero })
			end
		end
		-- packed round the middle in a tight bundle
		for index, item in caught do
			local angle = (index - 1) / math.max(#caught, 1) * 2 * math.pi
			local ring = if #caught > 1 then 1.3 + 0.25 * #caught else 0
			item.slot = Vector3.new(math.cos(angle) * ring, 0, math.sin(angle) * ring)
			item.target.model:SetAttribute("Roped", true)
			local inward = centre - item.from
			item.target.hurt(
				(brand.cinchDamage or 0) * damage / brand.damage,
				"Gunshot",
				item.target.root.CFrame:PointToWorldSpace(BODY),
				if inward.Magnitude > 1e-3 then inward.Unit else aim
			)
		end
		use.caught = caught
	end

	-- Where the bundle is: dragged in, held, hauled up and slammed.
	local standing = 3 -- a root's height over the ground it stands on
	for _, item in use.caught :: { Caught } do
		local home = centre + item.slot + Vector3.new(0, standing, 0)
		if stage == "cinch" then
			local e = 1 - (1 - u) * (1 - u)
			holdAt(item, item.from:Lerp(home, e))
		elseif stage == "hold" then
			holdAt(item, home + Vector3.new(0, 0.6, 0))
		elseif stage == "slam" then
			holdAt(item, home + Vector3.new(0, Movement.Brand.slamHeight(brand, u), 0))
		end
	end
	if stage == "slam" and u >= Movement.Brand.SLAM_HIT and not use.slammed then
		use.slammed = true
		for _, item in use.caught :: { Caught } do
			item.target.hurt(damage, brand.finisher, item.target.root.CFrame:PointToWorldSpace(BODY), Vector3.new(0, -1, 0))
		end
	end
end

-- Dead Man's Hand: the targets are picked as the cards leave the hand (the
-- start of the charge), nearest first, and sent to clients so the cards fly
-- to the same ones. Each card is shot on time.
local function cards(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	local count = brand.cards or 5
	if elapsed < (brand.drawSeconds or 0) or use.fired >= count then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil then
		return
	end
	local damage, reach = powered(user, brand)
	if use.marks == nil then
		local found = {}
		local root = user.model:FindFirstChild("HumanoidRootPart")
		local from = if root and root:IsA("BasePart") then root.Position else at
		for _, target in targetsNear(user, brand, from, reach + TALL) do
			local off = target.root.Position - from
			if Vector3.new(off.X, 0, off.Z).Magnitude <= reach and math.abs(off.Y) <= TALL then
				table.insert(found, { target = target, distance = off.Magnitude })
			end
		end
		table.sort(found, function(a, b)
			return a.distance < b.distance
		end)
		local marks: { Target } = {}
		for i = 1, math.min(count, #found) do
			table.insert(marks, found[i].target)
		end
		use.marks = marks
		local models = {}
		for _, target in marks do
			table.insert(models, target.model)
		end
		Net.toAll("Results", {
			kind = "brandMarks",
			shooter = if user.player then user.player.UserId else nil,
			model = if user.player then nil else user.model,
			started = started,
			targets = models,
		})
	end
	if not userAlive(user) then
		use.fired = count -- the shooter is down: the cards never burst
		return
	end
	local marks = use.marks :: { Target }
	while use.fired < count and elapsed >= Movement.Brand.cardShotAt(brand, use.fired + 1) do
		use.fired += 1
		local n = use.fired
		local last = n == count
		local mark = if #marks > 0 then marks[(n - 1) % #marks + 1] else nil
		local point
		if mark and mark.root.Parent then
			point = mark.root.CFrame:PointToWorldSpace(BODY)
			mark.hurt(damage, if last then brand.finisher else "HeavyShot", point, aim)
		else
			-- nobody to mark: the card bursts on the ground ahead
			local right = Vector3.new(-aim.Z, 0, aim.X)
			point = groundAt(at + aim * (12 + 3 * n) + right * ((n - 3) * 4))
		end
		-- the burst splashes everyone else near the card
		local splash = brand.splash or 6
		local splashDamage = (brand.splashDamage or 0) * damage / brand.damage
		if splashDamage > 0 then
			for _, other in targetsNear(user, brand, point, splash + 2) do
				if mark == nil or other.key ~= mark.key then
					local away = other.root.Position - point
					other.hurt(splashDamage, "Gunshot", other.root.CFrame:PointToWorldSpace(BODY), if away.Magnitude > 1e-3 then away.Unit else aim)
				end
			end
		end
	end
end

-- Sheriff's Star: every tick, everyone within reach of the star takes a cut,
-- up to the cap; while it grinds it drags anyone near it in.
local function star(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local tick = brand.tick or 0.1
	local flight = (brand.outSeconds or 0) + (brand.grindSeconds or 0) + (brand.backSeconds or 0)
	local total = math.floor(flight / tick + 1e-6)
	if use.fired >= total then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil then
		return
	end
	if not userAlive(user) then
		use.fired = total -- the thrower is down: the star is gone
		return
	end
	local damage, reach = powered(user, brand)
	local grown = damage / (brand.damage * user.scale)
	local cap = (brand.cap or math.huge) * grown * user.scale
	local root = user.model:FindFirstChild("HumanoidRootPart")
	local home = if root and root:IsA("BasePart") then root.Position + CHEST else nil
	local released = brand.riseSeconds + (brand.throwAt or 0)
	while use.fired < total and now - started >= released + (use.fired + 1) * tick do
		use.fired += 1
		local position, stage = Movement.Brand.starAt(brand, released + use.fired * tick, at, aim, home)
		if position == nil then
			continue
		end
		for _, target in targetsNear(user, brand, position, math.max(reach, brand.pullRadius or 0) + 4) do
			local off = target.root.Position - position
			local flat = Vector3.new(off.X, 0, off.Z)
			if flat.Magnitude <= reach and math.abs(off.Y) <= reach then
				local room = cap - (use.taken[target.key] or 0)
				local amount = math.min(damage, room)
				if amount > 0 then
					use.taken[target.key] = (use.taken[target.key] or 0) + amount
					target.hurt(amount, "Gunshot", target.root.CFrame:PointToWorldSpace(BODY), if flat.Magnitude > 1e-3 then flat.Unit else aim)
				end
			end
			-- the grind drags them in
			if stage == "grind" and target.npc and not target.root.Anchored and flat.Magnitude > 2.5 and flat.Magnitude <= (brand.pullRadius or 0) then
				local inward = -flat.Unit * (brand.pullSpeed or 0)
				local v = target.root.AssemblyLinearVelocity
				target.root.AssemblyLinearVelocity = Vector3.new(inward.X, v.Y, inward.Z)
			end
		end
	end
end

-- Who sent a Results message about this user: a player's UserId, or an NPC's model.
local function from(user: User): (number?, Model?)
	if user.player then
		return user.player.UserId, nil
	end
	return nil, user.model
end

-- Flash Draw: marks who the dash passed as it stops, hits them cutAt later.
local function dash(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	local stopped = brand.riseSeconds + (brand.actSeconds or 0.2)
	if elapsed < stopped or use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	local root = user.model:FindFirstChild("HumanoidRootPart")
	if at == nil or root == nil or not root:IsA("BasePart") then
		use.done = true
		return
	end
	local damage = powered(user, brand)
	if use.marks == nil then
		-- the line it really ran (a wall may have stopped it short)
		local finish = root.Position
		local start = Vector3.new(at.X, finish.Y, at.Z)
		local run = finish - start
		local length = run.Magnitude
		local along = if length > 1e-3 then run / length else aim
		local half = (brand.width or 10) / 2
		local marks = {}
		for _, target in targetsNear(user, brand, start + run / 2, length / 2 + half + TALL) do
			local off = target.root.Position - start
			local t = math.clamp(off:Dot(along), 0, length)
			local side = off - along * t
			if Vector3.new(side.X, 0, side.Z).Magnitude <= half and math.abs(side.Y) <= TALL then
				table.insert(marks, target)
			end
		end
		use.marks = marks
	end
	if elapsed < stopped + (brand.cutAt or 0.5) then
		return
	end
	use.done = true
	if not userAlive(user) then
		return
	end
	for _, target in use.marks :: { Target } do
		local point = target.root.CFrame:PointToWorldSpace(BODY)
		target.hurt(damage, brand.finisher, point, aim)
		if target.npc and not target.root.Anchored then
			target.root.AssemblyLinearVelocity = aim * 10 + Vector3.new(0, 34, 0)
		end
	end
end

-- Curtain Call: at each shot, the target nearest the aim line in the cone
-- that the rifle can see; the last shot crits and throws NPCs back.
local SNIPE_EYE = Vector3.new(0, 0.9, 0) -- the rifle's height over the kneeling root
local function snipe(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	local total = Movement.Brand.snipeCount(brand)
	if use.fired >= total then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	local root = user.model:FindFirstChild("HumanoidRootPart")
	if at == nil or root == nil or not root:IsA("BasePart") then
		use.fired = total
		return
	end
	local damage, reach = powered(user, brand)
	local half = math.rad((brand.cone or 50) / 2)
	while use.fired < total and elapsed >= Movement.Brand.snipeAt(brand, use.fired + 1) do
		use.fired += 1
		if not userAlive(user) then
			use.fired = total
			return
		end
		local last = use.fired == total
		local eye = root.Position + SNIPE_EYE
		local best: Target? = nil
		local bestAngle = math.huge
		for _, target in targetsNear(user, brand, eye, reach) do
			local point = target.root.CFrame:PointToWorldSpace(BODY)
			local off = point - eye
			local flat = Vector3.new(off.X, 0, off.Z)
			if flat.Magnitude < 1e-3 then
				continue
			end
			local angle = math.acos(math.clamp(flat.Unit:Dot(aim), -1, 1))
			if angle <= half and angle < bestAngle and clear(eye, point) then
				best, bestAngle = target, angle
			end
		end
		local point = if best then best.root.CFrame:PointToWorldSpace(BODY) else eye + aim * reach
		if best then
			local along = (point - eye).Unit
			if last then
				best.hurt(damage * (brand.critMultiplier or 3), brand.finisher, point, along)
				if best.npc and not best.root.Anchored then
					local flat = Vector3.new(along.X, 0, along.Z)
					best.root.AssemblyLinearVelocity = (if flat.Magnitude > 1e-3 then flat.Unit else aim) * 45 + Vector3.new(0, 24, 0)
				end
			else
				best.hurt(damage, "HeavyShot", point, along)
			end
		end
		local shooter, model = from(user)
		Net.toAll("Results", {
			kind = "brandSnipe",
			shooter = shooter,
			model = model,
			started = started,
			shot = use.fired,
			point = point,
			hit = best ~= nil,
		})
	end
end

-- Collateral Damage: at the shot, where the slug stops (the first target in
-- its path, a wall, or its range) is worked out and sent (Results
-- "brandSlug"); when it gets there, the slug's hit and the cone's burst.
local function slug(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if elapsed < brand.riseSeconds or use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	local root = user.model:FindFirstChild("HumanoidRootPart")
	if at == nil or root == nil or not root:IsA("BasePart") then
		use.done = true
		return
	end
	local damage, reach = powered(user, brand)
	if use.marks == nil then
		if not userAlive(user) then
			use.done = true
			return
		end
		-- where the shot was fired from: before the kick moved the body
		local start = Vector3.new(at.X, root.Position.Y, at.Z)
		local _, _, open = BrandService.beamLine(root, aim, brand.slugRange or 28)
		local stop = math.min(open, brand.slugRange or 28)
		local first: Target? = nil
		local half = (brand.width or 3) / 2
		for _, target in targetsNear(user, brand, start + aim * (stop / 2), stop / 2 + half + TALL) do
			local off = target.root.Position - start
			local t = off:Dot(aim)
			local side = off - aim * t
			if t > 0 and t < stop and Vector3.new(side.X, 0, side.Z).Magnitude <= half + 1 and math.abs(side.Y) <= TALL then
				stop, first = t, target
			end
		end
		local burst = start + aim * stop
		use.marks = { first }
		use.rounds = { { burst = burst, at = brand.riseSeconds + stop / (brand.slugSpeed or 180) } }
		local shooter, model = from(user)
		Net.toAll("Results", {
			kind = "brandSlug",
			shooter = shooter,
			model = model,
			started = started,
			from = start,
			burst = burst,
			hitAt = use.rounds[1].at,
		})
	end
	local round = (use.rounds :: { any })[1]
	if elapsed < round.at then
		return
	end
	use.done = true
	local burst: Vector3 = round.burst
	local first = (use.marks :: { any })[1] :: Target?
	if first and first.root.Parent then
		first.hurt(damage, brand.finisher, first.root.CFrame:PointToWorldSpace(BODY), aim)
	end
	local cone = (brand.coneDamage or damage) * damage / brand.damage
	local half = math.rad((brand.cone or 70) / 2)
	local launch = brand.launch or Vector2.new(40, 22)
	for _, target in targetsNear(user, brand, burst, reach + TALL) do
		local off = target.root.Position - burst
		local flat = Vector3.new(off.X, 0, off.Z)
		local ahead = flat:Dot(aim)
		local near = flat.Magnitude < 2.5 -- right at the burst counts too
		if not near and (ahead <= 0 or flat.Magnitude > reach or math.acos(math.clamp(flat.Unit:Dot(aim), -1, 1)) > half) then
			continue
		end
		if math.abs(off.Y) > TALL then
			continue
		end
		local share = 1 - 0.5 * math.clamp(flat.Magnitude / reach, 0, 1)
		local out = if flat.Magnitude > 1e-3 then flat.Unit else aim
		if first == nil or target.key ~= first.key then
			target.hurt(cone * share, "HeavyShot", target.root.CFrame:PointToWorldSpace(BODY), out)
		end
		if target.npc and not target.root.Anchored then
			target.root.AssemblyLinearVelocity = (out * 0.4 + aim * 0.6).Unit * launch.X * share + Vector3.new(0, launch.Y, 0)
		end
	end
end

-- Holds an NPC where it stands (an AlignPosition, like Roundup's) until
-- unpin, never longer than `seconds`. Players are left free.
local function pin(use: Use, target: Target, seconds: number)
	if not target.npc or target.root.Anchored or target.root.Parent == nil then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "BrandPin"
	attachment.Parent = target.root
	local align = Instance.new("AlignPosition")
	align.Name = "BrandPin"
	align.Mode = Enum.PositionAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.MaxForce = 1e7
	align.MaxVelocity = 400
	align.Responsiveness = 120
	align.Position = target.root.Position
	align.Parent = target.root
	Debris:AddItem(attachment, seconds)
	Debris:AddItem(align, seconds)
	local pins = use.pins or {}
	table.insert(pins, attachment)
	table.insert(pins, align)
	use.pins = pins
end

local function unpin(use: Use)
	for _, item in use.pins or {} do
		item:Destroy()
	end
	use.pins = nil
end

-- The foe nearest the aim line within `cone` degrees and `reach` studs of
-- `eye` that `eye` can see (nil: nobody).
local function sighted(user: User, brand: Brands.Brand, eye: Vector3, aim: Vector3, reach: number, cone: number): Target?
	local half = math.rad(cone / 2)
	local best: Target? = nil
	local bestAngle = math.huge
	for _, target in targetsNear(user, brand, eye, reach) do
		local point = target.root.CFrame:PointToWorldSpace(BODY)
		local flat = Vector3.new(point.X - eye.X, 0, point.Z - eye.Z)
		if flat.Magnitude < 1e-3 then
			continue
		end
		local angle = math.acos(math.clamp(flat.Unit:Dot(aim), -1, 1))
		if angle <= half and angle < bestAngle and clear(eye, point) then
			best, bestAngle = target, angle
		end
	end
	return best
end

-- High Noon: at the start of the fire phase the foe in the sights is called
-- out (Results "brandDuel") and, an NPC, held; at the draw it takes the shot.
local function duel(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if elapsed < brand.riseSeconds or use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	local root = user.model:FindFirstChild("HumanoidRootPart")
	if at == nil or root == nil or not root:IsA("BasePart") then
		use.done = true
		unpin(use)
		return
	end
	local damage, reach = powered(user, brand)
	local eye = root.Position + Vector3.new(0, 1.5, 0)
	local shotAt = Movement.Brand.duelShotAt(brand)
	if use.marks == nil then
		if not userAlive(user) then
			use.done = true
			return
		end
		local foe = sighted(user, brand, eye, aim, reach, brand.cone or 60)
		use.marks = { foe }
		if foe then
			pin(use, foe, shotAt - elapsed + 0.2)
		end
		local shooter, model = from(user)
		Net.toAll("Results", {
			kind = "brandDuel",
			shooter = shooter,
			model = model,
			started = started,
			target = if foe then foe.model else nil,
			point = if foe then foe.root.CFrame:PointToWorldSpace(BODY) else eye + aim * math.min(reach, 40),
		})
	end
	if elapsed < shotAt then
		return
	end
	use.done = true
	unpin(use)
	if not userAlive(user) then
		return
	end
	local foe = (use.marks :: { any })[1] :: Target?
	if foe and foe.root.Parent then
		local point = foe.root.CFrame:PointToWorldSpace(BODY)
		if (point - eye).Magnitude <= reach * 1.25 then
			local along = (point - eye).Unit
			foe.hurt(damage, brand.finisher, point, along)
			if foe.npc and not foe.root.Anchored then
				local flat = Vector3.new(along.X, 0, along.Z)
				foe.root.AssemblyLinearVelocity = (if flat.Magnitude > 1e-3 then flat.Unit else aim) * 55 + Vector3.new(0, 26, 0)
			end
		end
	end
end

-- Ink Brand: as the circle closes, NPCs inside are held (Results
-- "brandInk" says who); as it erupts, everyone inside takes the damage and
-- NPCs are thrown up.
local function ink(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if elapsed < Movement.Brand.inkSealAt(brand) or use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil then
		use.done = true
		unpin(use)
		return
	end
	local damage, reach = powered(user, brand)
	local centre = Movement.Brand.inkCentre(brand, at, aim)
	local eruptAt = Movement.Brand.inkEruptAt(brand)
	if use.marks == nil then
		if not userAlive(user) then
			use.done = true
			return
		end
		local held = {}
		local models = {}
		for _, target in targetsNear(user, brand, centre, reach) do
			local off = target.root.Position - centre
			if Vector3.new(off.X, 0, off.Z).Magnitude <= reach and math.abs(off.Y) <= TALL then
				table.insert(held, target)
				table.insert(models, target.model)
				pin(use, target, eruptAt - elapsed + 0.2)
			end
		end
		use.marks = held
		local shooter, model = from(user)
		Net.toAll("Results", {
			kind = "brandInk",
			shooter = shooter,
			model = model,
			started = started,
			centre = centre,
			held = models,
		})
	end
	if elapsed < eruptAt then
		return
	end
	use.done = true
	unpin(use)
	if not userAlive(user) then
		return
	end
	for _, target in targetsNear(user, brand, centre, reach + TALL) do
		local off = target.root.Position - centre
		if Vector3.new(off.X, 0, off.Z).Magnitude > reach or math.abs(off.Y) > TALL then
			continue
		end
		local point = target.root.CFrame:PointToWorldSpace(BODY)
		target.hurt(damage, brand.finisher, point, Vector3.new(0, 1, 0))
		if target.npc and not target.root.Anchored then
			target.root.AssemblyLinearVelocity = Vector3.new(0, 38, 0)
		end
	end
end

-- Ricochet: the whole run is worked out as the bolt leaves (Results
-- "brandRicochet": each foe, where, and when), then each is hit on time.
local function ricochet(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if elapsed < brand.riseSeconds or use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	local root = user.model:FindFirstChild("HumanoidRootPart")
	if at == nil or root == nil or not root:IsA("BasePart") then
		use.done = true
		return
	end
	local damage, reach = powered(user, brand)
	if use.rounds == nil then
		if not userAlive(user) then
			use.done = true
			return
		end
		local muzzle = root.Position + Vector3.new(0, 0.4, 0) + aim * 1.5
		local hops = {}
		local seen = {}
		local last = muzzle
		local speed = brand.boltSpeed or 140
		local t = brand.riseSeconds
		local current = sighted(user, brand, muzzle, aim, reach, brand.cone or 70)
		while current and #hops < (brand.bounces or 7) do
			seen[current.key] = true
			local point = current.root.CFrame:PointToWorldSpace(BODY)
			t += math.clamp((point - last).Magnitude / speed, 0.08, 0.24)
			table.insert(hops, { target = current, point = point, at = t })
			speed *= 1.2
			last = point
			local nearest: Target? = nil
			local best = math.huge
			for _, target in targetsNear(user, brand, point, brand.bounceRange or 26) do
				if not seen[target.key] then
					local there = target.root.CFrame:PointToWorldSpace(BODY)
					local d = (there - point).Magnitude
					if d < best and clear(point, there) then
						nearest, best = target, d
					end
				end
			end
			current = nearest
		end
		use.rounds = hops
		local models, points, times = {}, {}, {}
		for n, hop in hops do
			models[n] = hop.target.model
			points[n] = hop.point
			times[n] = hop.at
		end
		local miss: Vector3? = nil
		if #hops == 0 then
			local from0, along, distance = BrandService.beamLine(root, aim, reach)
			miss = from0 + along * distance
		end
		local shooter, model = from(user)
		Net.toAll("Results", {
			kind = "brandRicochet",
			shooter = shooter,
			model = model,
			started = started,
			from = muzzle,
			models = models,
			points = points,
			times = times,
			miss = miss,
		})
	end
	local hops = use.rounds :: { any }
	while use.fired < #hops and elapsed >= hops[use.fired + 1].at do
		use.fired += 1
		local n = use.fired
		local hop = hops[n]
		local before = if n > 1 then hops[n - 1].point else hop.point - aim
		if hop.target.root.Parent then
			local amount = damage * (1 + (brand.bounceGrowth or 0.25) * (n - 1))
			hop.target.hurt(amount, if n == #hops then brand.finisher else "HeavyShot", hop.point, (hop.point - before).Unit)
		end
	end
	if use.fired >= #hops then
		use.done = true
	end
end

-- Lights Out: as the dash ends, the foe right in front takes the shot and
-- (an NPC) is launched along the aim (Results "brandLightsOut"); everyone
-- on its line is hit as it passes them.
local function lightsOut(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	local blastAt = Movement.Brand.blastAt(brand)
	if elapsed < blastAt or use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	local root = user.model:FindFirstChild("HumanoidRootPart")
	if at == nil or root == nil or not root:IsA("BasePart") then
		use.done = true
		return
	end
	local damage, reach = powered(user, brand)
	local speed = brand.launchSpeed or 120
	if use.rounds == nil then
		if not userAlive(user) then
			use.done = true
			return
		end
		local front = root.Position
		local foe: Target? = nil
		local best = math.huge
		for _, target in targetsNear(user, brand, front + aim * 3, 8) do
			local off = target.root.Position - front
			local flat = Vector3.new(off.X, 0, off.Z)
			if flat.Magnitude < best and (flat.Magnitude < 2 or flat.Unit:Dot(aim) > 0.4) and math.abs(off.Y) <= TALL then
				foe, best = target, flat.Magnitude
			end
		end
		local point = if foe then foe.root.CFrame:PointToWorldSpace(BODY) else front + aim * 2.5
		local _, _, open = BrandService.beamLine(root, aim, reach)
		local stop = math.min(open, reach)
		use.marks = { foe }
		use.rounds = { { start = point, aim = aim, stop = stop } }
		if foe then
			foe.hurt(damage, brand.finisher, point, aim)
			if foe.npc and not foe.root.Anchored then
				foe.root.AssemblyLinearVelocity = aim * speed + Vector3.new(0, 16, 0)
			end
		end
		local shooter, model = from(user)
		Net.toAll("Results", {
			kind = "brandLightsOut",
			shooter = shooter,
			model = model,
			started = started,
			target = if foe then foe.model else nil,
			point = point,
			finish = point + aim * stop,
			flight = stop / speed,
		})
		if foe == nil then
			use.done = true
			return
		end
	end
	local round = (use.rounds :: { any })[1]
	local first = (use.marks :: { any })[1] :: Target?
	local flown = (elapsed - blastAt) * speed
	if flown >= round.stop + 4 then
		use.done = true
	end
	local half = (brand.width or 5) / 2
	local along: Vector3 = round.aim
	local collateral = (brand.collateral or 70) * damage / brand.damage
	for _, target in targetsNear(user, brand, round.start + along * (round.stop / 2), round.stop / 2 + half + TALL) do
		if (first and target.key == first.key) or use.struck[target.key] then
			continue
		end
		local off = target.root.Position - round.start
		local t = off:Dot(along)
		local side = off - along * t
		if t > 0 and t <= math.min(flown, round.stop + 2) and Vector3.new(side.X, 0, side.Z).Magnitude <= half and math.abs(side.Y) <= TALL then
			use.struck[target.key] = true
			local point = target.root.CFrame:PointToWorldSpace(BODY)
			target.hurt(collateral, "HeavyShot", point, along)
			if target.npc and not target.root.Anchored then
				local flat = Vector3.new(side.X, 0, side.Z)
				local out = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(along.Z, 0, -along.X)
				target.root.AssemblyLinearVelocity = (out * 0.7 + along * 0.5) * 50 + Vector3.new(0, 28, 0)
			end
		end
	end
end

-- Gun Kata: picks who each jump shoots as the body vanishes (nearest first,
-- round again if there are fewer), sends them (Results "brandKata"), hurts
-- each jump's target at its shot, then everyone shot again on the click.
local function kata(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if elapsed < brand.riseSeconds or use.done then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil then
		use.done = true
		return
	end
	local damage, reach = powered(user, brand)
	local jumps = brand.jumps or 6
	if use.marks == nil then
		local picked: { Target } = {}
		if userAlive(user) then
			local pool = targetsNear(user, brand, at, reach + TALL)
			local distance: { [Target]: number } = {}
			for _, target in pool do
				local off = target.root.Position - at
				if Vector3.new(off.X, 0, off.Z).Magnitude <= reach and math.abs(off.Y) <= reach then
					distance[target] = off.Magnitude
					table.insert(picked, target)
				end
			end
			table.sort(picked, function(a, b)
				return distance[a] < distance[b]
			end)
			while #picked > jumps do
				table.remove(picked)
			end
		end
		local order: { Target } = {}
		for n = 1, if #picked > 0 then jumps else 0 do
			order[n] = picked[(n - 1) % #picked + 1]
		end
		use.marks = order
		local models, points = {}, {}
		for n, target in order do
			models[n] = target.model
			points[n] = target.root.CFrame:PointToWorldSpace(BODY)
		end
		local shooter, model = from(user)
		Net.toAll("Results", {
			kind = "brandKata",
			shooter = shooter,
			model = model,
			started = started,
			targets = models,
			points = points,
		})
	end
	local order = use.marks :: { Target }
	while use.fired < #order and elapsed >= Movement.Brand.kataShotAt(brand, use.fired + 1) do
		use.fired += 1
		local target = order[use.fired]
		if target.root.Parent and userAlive(user) then
			local away = target.root.Position - at
			target.hurt(damage, "HeavyShot", target.root.CFrame:PointToWorldSpace(BODY), if away.Magnitude > 1e-3 then away.Unit else aim)
		end
	end
	if elapsed < Movement.Brand.kataClickAt(brand) then
		return
	end
	use.done = true
	if not userAlive(user) then
		return
	end
	local click = (brand.clickDamage or brand.damage) * damage / brand.damage
	local seen: { [any]: boolean } = {}
	for _, target in order do
		if seen[target.key] or target.root.Parent == nil then
			continue
		end
		seen[target.key] = true
		local away = target.root.Position - at
		local flat = Vector3.new(away.X, 0, away.Z)
		local out = if flat.Magnitude > 1e-3 then flat.Unit else aim
		target.hurt(click, brand.finisher, target.root.CFrame:PointToWorldSpace(BODY), out)
		if target.npc and not target.root.Anchored then
			target.root.AssemblyLinearVelocity = out * 8 + Vector3.new(0, 30, 0)
		end
	end
end

-- Iron Deputy: a shot every shotEvery while it stands, at the nearest target in sight.
local TURRET_HEAD = Vector3.new(0, 3.3, 0) -- the revolvers' height over the ground it stands on
local function turret(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local total = Brands.shots(brand)
	if use.fired >= total then
		return
	end
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil then
		return
	end
	if not userAlive(user) then
		use.fired = total -- its owner is down: it stops
		return
	end
	local damage, reach = powered(user, brand)
	local head = Movement.Brand.turretAt(brand, at, aim) + TURRET_HEAD
	local shooter, model = from(user)
	while use.fired < total and now - started >= Movement.Brand.turretShotAt(brand, use.fired + 1) do
		use.fired += 1
		local best, bestD = nil, math.huge
		for _, target in targetsNear(user, brand, head, reach) do
			local point = target.root.CFrame:PointToWorldSpace(BODY)
			local d = (point - head).Magnitude
			if d < bestD and clear(head, point) then
				best, bestD = target, d
			end
		end
		if best then
			local point = best.root.CFrame:PointToWorldSpace(BODY)
			local away = point - head
			best.hurt(damage, "Gunshot", point, if away.Magnitude > 1e-3 then away.Unit else aim)
			Net.toAll("Results", {
				kind = "brandTurret",
				shooter = shooter,
				model = model,
				started = started,
				shot = use.fired,
				point = point,
			})
		end
	end
end

-- Powder Keg: the blast, once, when the shot hits it.
local function keg(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local blast = Movement.Brand.kegBlastAt(brand)
	if use.done or now - started < blast then
		return
	end
	use.done = true
	local at, aim = Movement.Brand.origin(user.model)
	if at == nil or not userAlive(user) then
		return -- nobody shot it: it never blows
	end
	local centre = Movement.Brand.kegAt(brand, blast - 1e-3, at, aim)
	if centre == nil then
		return
	end
	local damage, reach = powered(user, brand)
	local edge = brand.edgeShare or 0.4
	local launch = brand.launch or Vector2.new(40, 50)
	for _, target in targetsNear(user, brand, centre, reach + 2) do
		local off = target.root.Position - centre
		local d = off.Magnitude
		if d <= reach + 1 then
			local share = 1 - (1 - edge) * math.clamp(d / reach, 0, 1)
			local flat = Vector3.new(off.X, 0, off.Z)
			local outward = if flat.Magnitude > 0.1 then flat.Unit else aim
			target.hurt(damage * share, brand.finisher, target.root.CFrame:PointToWorldSpace(BODY), outward)
			if target.npc and not target.root.Anchored then
				target.root.AssemblyLinearVelocity = outward * launch.X * share + Vector3.new(0, launch.Y * (0.5 + 0.5 * share), 0)
			end
		end
	end
end

-- The ranged Wild West set (2026-12-02) ------------------------------------
-- Each lands on BrandTarget (Movement.Brand.target): where the shooter's
-- camera looked as the use began.

-- Everyone within `radius` of `centre` across the ground (and TALL above or
-- below it).
local function inside(user: User, brand: Brands.Brand, centre: Vector3, radius: number): { Target }
	local list: { Target } = {}
	for _, target in targetsNear(user, brand, centre, radius + TALL) do
		local off = target.root.Position - centre
		if Vector3.new(off.X, 0, off.Z).Magnitude <= radius and math.abs(off.Y) <= TALL then
			table.insert(list, target)
		end
	end
	return list
end

local function stillUp(target: Target): boolean
	if target.root.Parent == nil then
		return false
	end
	if target.npc then
		return target.key.alive == true
	end
	local humanoid = target.model:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- Buzzard Circle: each bird picks its foe as it leaves the circle (Results
-- "brandBuzzard": who, and where it lands; a foe dived on least, then
-- nearest the middle), and hits as it lands. With nobody under the circle
-- it lands in the dirt.
local function buzzards(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	local total = brand.buzzards or 6
	local centre = Movement.Brand.target(user.model)
	if centre == nil or use.done then
		return
	end
	local damage, reach = powered(user, brand)
	local shooter, model = from(user)
	use.marks = use.marks or {}
	local landings = use.marks :: { any }
	while use.fired < total and elapsed >= Movement.Brand.buzzardDiveAt(brand, use.fired + 1) do
		use.fired += 1
		local n = use.fired
		if not userAlive(user) then
			use.done = true -- its caller is down: the rest fly off
			return
		end
		local best: Target? = nil
		local bestDives, bestD = math.huge, math.huge
		for _, target in inside(user, brand, centre, reach) do
			local dives = use.taken[target.key] or 0
			local d = (target.root.Position - centre).Magnitude
			if dives < bestDives or (dives == bestDives and d < bestD) then
				best, bestDives, bestD = target, dives, d
			end
		end
		local point
		if best then
			use.taken[best.key] = bestDives + 1
			point = best.root.CFrame:PointToWorldSpace(BODY)
		else
			local rng = Random.new(math.floor(started * 1000) % 1000003 * 13 + n)
			local a = rng:NextNumber(0, 2 * math.pi)
			local r = reach * 0.7 * math.sqrt(rng:NextNumber())
			point = groundAt(centre + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r))
		end
		table.insert(landings, { n = n, target = best, landAt = Movement.Brand.buzzardLandAt(brand, n) })
		Net.toAll("Results", {
			kind = "brandBuzzard",
			shooter = shooter,
			model = model,
			started = started,
			n = n,
			target = if best then best.model else nil,
			point = point,
		})
	end
	for i = #landings, 1, -1 do
		local landing = landings[i]
		if elapsed < landing.landAt then
			continue
		end
		table.remove(landings, i)
		local target = landing.target :: Target?
		if target and stillUp(target) and (target.root.Position - centre).Magnitude <= reach + 10 then
			local point = target.root.CFrame:PointToWorldSpace(BODY)
			target.hurt(damage, if landing.n == total then brand.finisher else "Gunshot", point, Vector3.new(0, -1, 0))
			if target.npc and not target.root.Anchored then
				target.root.AssemblyLinearVelocity += Vector3.new(0, 18, 0)
			end
		end
	end
	if use.fired >= total and #landings == 0 then
		use.done = true
	end
end

-- Hot Iron: the slam, then the brand's burns.
local function iron(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if use.done or elapsed < Movement.Brand.ironSlamAt(brand) then
		return
	end
	local centre = Movement.Brand.target(user.model)
	if centre == nil or not userAlive(user) then
		use.done = true -- its caller is down: the iron never lands, or the brand goes cold
		return
	end
	local damage, reach = powered(user, brand)
	if use.fired == 0 then
		use.fired = 1
		for _, target in inside(user, brand, centre, reach) do
			local off = target.root.Position - centre
			local flat = Vector3.new(off.X, 0, off.Z)
			local outward = if flat.Magnitude > 0.1 then flat.Unit else Vector3.zero
			target.hurt(damage, brand.finisher, target.root.CFrame:PointToWorldSpace(BODY), Vector3.new(0, -1, 0))
			if target.npc and not target.root.Anchored then
				target.root.AssemblyLinearVelocity = outward * 30 + Vector3.new(0, 34, 0)
			end
		end
	end
	local ticks = brand.burnTicks or 6
	local burn = (brand.burnDamage or 0) * damage / brand.damage
	local burnRadius = (brand.burnRadius or brand.radius) * reach / brand.radius
	while use.fired <= ticks and elapsed >= Movement.Brand.ironBurnAt(brand, use.fired) do
		local n = use.fired
		use.fired += 1
		for _, target in inside(user, brand, centre, burnRadius) do
			target.hurt(burn, if n == ticks then brand.finisher else "Gunshot", target.root.CFrame:PointToWorldSpace(BODY), Vector3.new(0, 1, 0))
		end
	end
	if use.fired > ticks then
		use.done = true
	end
end

-- Black Gold: the gusher holds NPCs in the oil until the second shot lights
-- it; then everyone in the oil burns, NPCs are thrown up, and the burning
-- rain burns again.
local function gusher(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if use.done or elapsed < Movement.Brand.gushAt(brand) then
		return
	end
	local centre = Movement.Brand.target(user.model)
	if centre == nil then
		use.done = true
		return
	end
	local damage, reach = powered(user, brand)
	local igniteAt = Movement.Brand.igniteAt(brand)
	if use.marks == nil then
		use.marks = {}
		if userAlive(user) then
			for _, target in inside(user, brand, centre, reach) do
				pin(use, target, igniteAt - elapsed + 0.15)
			end
		end
	end
	if elapsed < igniteAt then
		return
	end
	if not userAlive(user) then
		use.done = true -- nobody lit it
		unpin(use)
		return
	end
	if use.fired == 0 then
		use.fired = 1
		unpin(use)
		for _, target in inside(user, brand, centre, reach) do
			local off = target.root.Position - centre
			local flat = Vector3.new(off.X, 0, off.Z)
			local outward = if flat.Magnitude > 0.1 then flat.Unit else Vector3.zero
			target.hurt(damage, brand.finisher, target.root.CFrame:PointToWorldSpace(BODY), Vector3.new(0, 1, 0))
			if target.npc and not target.root.Anchored then
				target.root.AssemblyLinearVelocity = outward * 15 + Vector3.new(0, 50, 0)
			end
		end
	end
	local ticks = brand.burnTicks or 2
	local burn = (brand.burnDamage or 0) * damage / brand.damage
	while use.fired <= ticks and elapsed >= Movement.Brand.gushBurnAt(brand, use.fired) do
		use.fired += 1
		for _, target in inside(user, brand, centre, reach) do
			target.hurt(burn, "Gunshot", target.root.CFrame:PointToWorldSpace(BODY), Vector3.new(0, -1, 0))
		end
	end
	if use.fired > ticks then
		use.done = true
	end
end

-- Is `position` under the wire from `a` to `b`: within `half` studs of it
-- across the ground, between the poles, and TALL of its feet? And how far
-- along it from `a`.
local function underWire(position: Vector3, a: Vector3, b: Vector3, half: number): (boolean, number)
	local span = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local length = span.Magnitude
	if length < 1e-3 then
		return false, 0
	end
	local along = span / length
	local p = Vector3.new(position.X - a.X, 0, position.Z - a.Z)
	local u = p:Dot(along)
	if u < -1 or u > length + 1 then
		return false, u
	end
	local side = (p - along * u).Magnitude
	return side <= half and math.abs(position.Y - (a.Y + b.Y) / 2) <= TALL, u
end

-- Telegraph Line: as each pulse leaves the first pole, everyone under the
-- wire is named (Results "brandTelegraph": the pulse and who, for the
-- jolts) and each is hit as the pulse runs past them, if still under it.
-- Then STOP (pulse 0): everyone under the wire, thrown clear of it.
local function telegraph(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local elapsed = now - started
	if use.done then
		return
	end
	local target = Movement.Brand.target(user.model)
	local at, aim = Movement.Brand.origin(user.model)
	local pulses, snapAt = Movement.Brand.telegraphPulses(brand)
	if target == nil or at == nil or #pulses == 0 then
		use.done = true
		return
	end
	if elapsed < pulses[1].at then
		return
	end
	if not userAlive(user) then
		use.done = true -- its caller is down: the line goes dead
		return
	end
	local damage = powered(user, brand)
	local a, b = Movement.Brand.telegraphPoles(brand, target, aim)
	local half = (brand.width or 8) / 2
	local length = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Magnitude
	local middle = (a + b) / 2
	local travel = brand.pulseSeconds or 0.32
	local shooter, model = from(user)

	local function under(): { Target }
		local list: { Target } = {}
		for _, t in targetsNear(user, brand, middle, length / 2 + half + TALL) do
			if (underWire(t.root.Position, a, b, half)) then
				table.insert(list, t)
			end
		end
		return list
	end
	local function named(list: { Target }): { Model }
		local models = {}
		for _, t in list do
			table.insert(models, t.model)
		end
		return models
	end

	use.marks = use.marks or {}
	local live = use.marks :: { any }
	while use.fired < #pulses and elapsed >= pulses[use.fired + 1].at do
		use.fired += 1
		local list = under()
		table.insert(live, { n = use.fired, targets = list, struck = {} })
		Net.toAll("Results", {
			kind = "brandTelegraph",
			shooter = shooter,
			model = model,
			started = started,
			pulse = use.fired,
			models = named(list),
		})
	end
	for i = #live, 1, -1 do
		local mark = live[i]
		local pulse = pulses[mark.n]
		local head = (elapsed - pulse.at) / travel * length
		for _, t in mark.targets do
			if mark.struck[t.key] or not stillUp(t) then
				continue
			end
			local still, u = underWire(t.root.Position, a, b, half)
			if u <= head then
				mark.struck[t.key] = true
				if still then
					local amount = damage * (if pulse.long then brand.dashMultiplier or 2.2 else 1)
					t.hurt(amount, "Gunshot", t.root.CFrame:PointToWorldSpace(BODY), Vector3.new(0, -1, 0))
				end
			end
		end
		if head > length + 2 then
			table.remove(live, i)
		end
	end

	if elapsed < snapAt then
		return
	end
	use.done = true
	local list = under()
	Net.toAll("Results", {
		kind = "brandTelegraph",
		shooter = shooter,
		model = model,
		started = started,
		pulse = 0,
		models = named(list),
	})
	local along = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Unit
	for _, t in list do
		t.hurt(damage * (brand.snapMultiplier or 6), brand.finisher, t.root.CFrame:PointToWorldSpace(BODY), Vector3.new(0, -1, 0))
		if t.npc and not t.root.Anchored then
			local p = Vector3.new(t.root.Position.X - a.X, 0, t.root.Position.Z - a.Z)
			local side = p - along * p:Dot(along)
			local away = if side.Magnitude > 0.1 then side.Unit else Vector3.new(-along.Z, 0, along.X)
			t.root.AssemblyLinearVelocity = away * 28 + Vector3.new(0, 22, 0)
		end
	end
end

-- Deals whatever shots of this user's Brand have come due.
local function deal(user: User, now: number)
	local model = user.model
	local brand = Movement.Brand.of(model)
	local started = Movement.Brand.startedAt(model)
	if brand == nil or started == nil then
		uses[model] = nil
		return
	end
	local use = uses[model]
	if use == nil or use.started ~= started then
		if use and use.caught and not use.done then
			letGo(use) -- a new use before the last catch let go
		end
		use = { started = started, fired = 0, struck = {}, rounds = nil, taken = {} }
		uses[model] = use
	end

	if brand.kind == "train" then
		train(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "lasso" then
		lasso(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "cards" then
		cards(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "star" then
		star(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "dash" then
		dash(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "kata" then
		kata(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "snipe" then
		snipe(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "slug" then
		slug(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "duel" then
		duel(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "ink" then
		ink(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "ricochet" then
		ricochet(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "lightsout" then
		lightsOut(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "turret" then
		turret(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "keg" then
		keg(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "buzzards" then
		buzzards(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "iron" then
		iron(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "gusher" then
		gusher(user, brand, use :: Use, started, now)
		return
	elseif brand.kind == "telegraph" then
		telegraph(user, brand, use :: Use, started, now)
		return
	end

	if brand.kind == "barrage" then
		rain(user, brand, use :: Use, started, now)
		return
	end

	if brand.kind == "beam" then
		if Movement.Brand.phase(model, now) ~= "fire" then
			return
		end
		local root = model:FindFirstChild("HumanoidRootPart")
		local alive
		if user.player then
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			alive = humanoid ~= nil and humanoid.Health > 0
		else
			alive = user.record ~= nil and user.record.alive
		end
		if alive and root and root:IsA("BasePart") then
			beam(user, root, brand, use.struck)
		end
		return
	end
	local total = Brands.shots(brand)
	if use.fired >= total then
		return
	end

	local root = model:FindFirstChild("HumanoidRootPart")
	local alive
	if user.player then
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		alive = humanoid ~= nil and humanoid.Health > 0
	else
		alive = user.record ~= nil and user.record.alive
	end
	if not alive or root == nil or not root:IsA("BasePart") then
		use.fired = total -- knocked out mid-spin: the rest never fire
		return
	end

	-- The first shot goes off as the spin starts, then one every `shotEvery`.
	local spinning = now - started - brand.riseSeconds
	local due = if spinning < 0 then 0 else math.min(total, math.floor(spinning / brand.shotEvery) + 1)
	while use.fired < due do
		use.fired += 1
		shoot(user, root, brand, use.fired, use.fired == total)
	end
end

local function update()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			deal({ model = character, player = player, record = nil, scale = 1 }, now)
		end
	end
	for model, user in npcs do
		if model.Parent == nil then
			npcs[model] = nil
		else
			deal(user, now)
		end
	end
end

-- Studio only: Workspace's "DevBrand" attribute, if it names a Brand.
local function devBrand(): string?
	if not RunService:IsStudio() then
		return nil
	end
	local key = Workspace:GetAttribute("DevBrand")
	return if Brands.get(key) then key :: string else nil
end

-- The Brand a player's character should carry: Studio's DevBrand, else the
-- one they took from the weapon stand (the player's "BrandChoice"
-- attribute), else the default.
local function brandFor(player: Player): string
	local chosen = player:GetAttribute("BrandChoice")
	return devBrand() or (if Brands.get(chosen) then chosen :: string else DEFAULT_BRAND)
end

-- Gives the character its Brand, but never swaps one under way: then it
-- waits for that one to end.
local function equip(player: Player)
	local character = player.Character
	if character == nil then
		return
	end
	local key = brandFor(player)
	if character:GetAttribute("Brand") == key then
		return
	end
	if Movement.Brand.isActive(character, time()) then
		task.delay(0.25, equip, player)
		return
	end
	character:SetAttribute("Brand", key)
end

-- The weapon stand (WeaponStand): `key` becomes this player's Brand now
-- (once any Brand under way ends) and on every respawn.
function BrandService.choose(player: Player, key: string)
	if Brands.get(key) == nil then
		return
	end
	player:SetAttribute("BrandChoice", key)
	equip(player)
end

function BrandService.start()
	local function watch(player: Player)
		if player:GetAttribute("Power") == nil then
			player:SetAttribute("Power", 1)
		end
		local function give(character: Model)
			character:SetAttribute("Brand", brandFor(player))
		end
		player.CharacterAdded:Connect(give)
		if player.Character then
			give(player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	-- Changing DevBrand mid-play swaps every character's Brand (clearing it
	-- goes back to each player's own pick).
	Workspace:GetAttributeChangedSignal("DevBrand"):Connect(function()
		for _, player in Players:GetPlayers() do
			equip(player)
		end
	end)
	-- The Legendary test panel (Client BrandTester): pick any Brand. Studio
	-- only, or the game's owner in a live server.
	Net.on("BrandPick", function(player: Player, key: any)
		if not (RunService:IsStudio() or player.UserId == game.CreatorId) then
			return
		end
		if typeof(key) == "string" and Brands.get(key) then
			BrandService.choose(player, key)
		end
	end)
	RunService.Heartbeat:Connect(update)
end

return BrandService
