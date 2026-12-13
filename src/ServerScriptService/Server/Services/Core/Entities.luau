--[[
	Entities (server)
	Players, NPCs, horses and wagons share the same parts.

	Architecture: Underneath everything.
	Flow: used by every NPC and combat service

	Working so far: health and hitboxes for NPC models (the test targets).

	  Entities.add(model, info)      make a record: health, and two fixed hitboxes
	  Entities.fromHitbox(part)      the record a hitbox belongs to, and "Head" or "Body"
	  Entities.weakPointAlong(r, p, d)  a weak point a shot finds just inside another box
	  Entities.damage(record, n)     take health off; returns what is left
	  Entities.restore(record, keepCredit?)  back to full health and alive
	  Entities.heal(record, keepCredit?)     back to full health, alive or not (a hidden creature stays hidden)
	  Entities.setMaxHealth(r, n)    a new most health, its share of health kept
	  Entities.setTargetable(r, on)  hitboxes answer raycasts, or don't
	  Entities.bodies()              every record's model, for raycasts to skip
	  Entities.within(pos, radius)   every living record that close, for area effects
	  Entities.living()              every living record, for one look over them all
	  Entities.livingCount()         how many records are alive
	  Entities.remove(record)
	  Entities.onKilled(fn(kill))    after each creature players kill (XP, dollars, later loot); returns a stop function

	Kill credit: every player who hurts a record (its lastHitBy, which
	DamageChain sets before each hit) is credited with its kill. Credit
	clears when it heals to full (restore, heal: respawn, calm heal) and when
	a player leaves; a new phase of the same fight keeps it (restore's
	keepCredit). On its final death (a creature with phases
	says which with finalDeath) onKilled listeners get a Kill naming its
	NpcTypes row, level, rank, reward tier and credited players, with how
	much each dealt since the last full heal (`damage`), against the
	health the whole fight took (`fightHealth`: every phase's pool, and a
	boss's growth with the group), for the Loot service's damage share. Practice targets (reward "none") and
	kills no player had a hand in never fire it, so a listener can pay out
	without checking.

	Hitboxes are fixed boxes, not body parts (project rule), so every avatar
	is the same size to hit. They are invisible parts in Workspace.Hitboxes,
	welded to the model's root: "Body" (2.6 x 4.2 x 1.6) and "Head" (1.5 cubed).
	Bullets raycast against them and skip the model itself.

	The model carries what clients need as attributes: EntityId, EntityName,
	Level, Rank, Health, MaxHealth. Each hitbox holds an ObjectValue named
	"Model" pointing at its model, so a client whose own tracer meets a hitbox
	knows what it hit without asking (the Feel controller's predicted hits).

	To build:
	  [ ] Players as records too (their own hitboxes, for PvP)
	  [ ] Shared parts beyond health and hitbox: position source, owner
	  [ ] Records for client-drawn NPCs that have no server model
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Experience = require(ReplicatedStorage.Shared.Tables.Experience)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)

local Entities = {}

export type Record = {
	id: number,
	model: Model,
	root: BasePart,
	name: string,
	type: string, -- its row in Tables.NpcTypes
	reward: Experience.Tier?, -- what its kill pays; nil for practice targets, which keep no credit
	level: number,
	rank: string, -- "mob", "elite", "boss"
	health: number,
	maxHealth: number,
	alive: boolean,
	lastHitBy: Player?, -- who fired the latest hit (DamageChain sets it before onHit)
	hurtBy: { [Player]: number }, -- players credited with its kill: the damage each dealt (cleared by a full heal)
	fightHealth: number, -- the health this fight has taken so far: each kept-credit phase's pool added up
	knockback: number, -- studs a second a hit shoves it (0: none)
	hitboxes: { BasePart },
	weakPoints: { BasePart }, -- boxes a shot finds even a little inside another of its boxes (weakPointAlong)
	onDeath: ((Record) -> ())?,
	onHit: ((Record, string, number, Player?) -> ())?, -- after each hit that lands (DamageChain): the zone hit ("Head" or "Body"), the damage and who shot it
	armor: ((Record, string, number) -> number)?, -- before each hit (DamageChain): the damage it takes from `amount` on that zone
	finalDeath: ((Record) -> boolean)?, -- at zero health: whether this is the real kill (nil: always)
}

export type Kill = {
	type: string, -- its row in Tables.NpcTypes
	name: string,
	level: number,
	rank: string,
	reward: Experience.Tier, -- its NpcTypes reward tier ("none" never fires)
	position: Vector3,
	killers: { Player }, -- every player credited, all still in the game
	damage: { [Player]: number }, -- what each killer dealt since its last full heal
	fightHealth: number, -- the whole fight's health, every phase's (Record.fightHealth)
}

local WEAK_DEPTH = 3 -- studs past where a shot meets a record's box that it still finds one of its weak points

local BODY = { size = Vector3.new(2.6, 4.2, 1.6), offset = CFrame.new(0, -0.9, 0) }
local HEAD = { size = Vector3.new(1.5, 1.5, 1.5), offset = CFrame.new(0, 1.65, 0) }

local records: { [number]: Record } = {}
local killListeners: { (Kill) -> () } = {}
local byHitbox: { [BasePart]: Record } = {}
local nextId = 0
local hitboxFolder: Folder

local function hitbox(record: Record, name: string, shape): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Size = shape.size
	part.CFrame = record.root.CFrame * shape.offset
	part.Transparency = 1
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true
	part.Massless = true
	part:SetAttribute("EntityId", record.id)
	local link = Instance.new("ObjectValue")
	link.Name = "Model"
	link.Value = record.model
	link.Parent = part
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = record.root
	weld.Part1 = part
	weld.Parent = part
	part.Parent = hitboxFolder
	byHitbox[part] = record
	return part
end

-- info: type (its NpcTypes row, which gives name, level and rank unless
-- overridden), maxHealth, and optionally knockback, onDeath, onHit, armor,
-- finalDeath and shapes.
function Entities.add(
	model: Model,
	info: {
		type: string,
		maxHealth: number,
		name: string?,
		level: number?,
		rank: string?,
		knockback: number?,
		onDeath: ((Record) -> ())?,
		onHit: ((Record, string, number, Player?) -> ())?,
		armor: ((Record, string, number) -> number)?,
		finalDeath: ((Record) -> boolean)?,
		-- Hitboxes other than the standard Body and Head (a monster's size):
		-- each a name (its zone), a size and an offset from the root; `weak`
		-- marks a weak point that may sit inside a bigger box (weakPointAlong).
		shapes: { { name: string, size: Vector3, offset: CFrame, weak: boolean? } }?,
	}
): Record?
	local row = NpcTypes[info.type]
	assert(row, `Entities: no NpcTypes row '{info.type}'`)
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	nextId += 1
	local record: Record = {
		id = nextId,
		model = model,
		root = root,
		name = info.name or row.name,
		type = info.type,
		reward = if row.reward == "none" then nil else row.reward,
		level = info.level or row.level,
		rank = info.rank or row.rank,
		health = info.maxHealth,
		maxHealth = info.maxHealth,
		alive = true,
		hurtBy = {},
		fightHealth = info.maxHealth,
		knockback = info.knockback or 0,
		hitboxes = {},
		weakPoints = {},
		onDeath = info.onDeath,
		onHit = info.onHit,
		armor = info.armor,
		finalDeath = info.finalDeath,
	}
	if info.shapes then
		for _, shape in info.shapes do
			local part = hitbox(record, shape.name, shape)
			table.insert(record.hitboxes, part)
			if shape.weak then
				table.insert(record.weakPoints, part)
			end
		end
	else
		record.hitboxes = { hitbox(record, "Body", BODY), hitbox(record, "Head", HEAD) }
	end
	records[record.id] = record
	model:SetAttribute("EntityId", record.id)
	model:SetAttribute("EntityName", record.name)
	model:SetAttribute("Level", record.level)
	model:SetAttribute("Rank", record.rank)
	model:SetAttribute("MaxHealth", record.maxHealth)
	model:SetAttribute("Health", record.health)
	return record
end

-- The record a hitbox part belongs to, and which box it is ("Head" or "Body").
function Entities.fromHitbox(part: Instance): (Record?, string?)
	local record = byHitbox[part :: BasePart]
	if record == nil then
		return nil, nil
	end
	return record, part.Name
end

-- The first of the record's weak points that answers raycasts within
-- WEAK_DEPTH studs on from where a shot met one of its boxes (`from`, unit
-- `direction`): a weak point inside the corner of a bigger armour box
-- still takes the shot aimed at it, never one from the far side.
function Entities.weakPointAlong(record: Record, from: Vector3, direction: Vector3): (BasePart?, Vector3?)
	if #record.weakPoints == 0 then
		return nil, nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = record.weakPoints
	local result = Workspace:Raycast(from, direction * WEAK_DEPTH, params)
	if result == nil then
		return nil, nil
	end
	return result.Instance :: BasePart, result.Position
end

-- After a final death: tells every listener who gets the kill.
local function creditKill(record: Record)
	local reward = record.reward
	if reward == nil then
		return
	end
	local killers = {}
	local damage = {}
	for player, dealt in record.hurtBy do
		if player.Parent ~= nil then
			table.insert(killers, player)
			damage[player] = dealt
		end
	end
	table.clear(record.hurtBy)
	if #killers == 0 then
		return
	end
	local kill: Kill = {
		type = record.type,
		name = record.name,
		level = record.level,
		rank = record.rank,
		reward = reward,
		position = record.root.Position,
		killers = killers,
		damage = damage,
		fightHealth = record.fightHealth,
	}
	for _, listener in table.clone(killListeners) do -- a listener may stop itself mid-loop
		task.spawn(listener, kill)
	end
end

-- Takes `amount` health off, crediting record.lastHitBy (DamageChain sets it
-- before each hit). Returns the health left; at zero the record is no longer alive.
-- TODO: take the attacker as an argument once DamageChain (T03's) passes it;
-- reading lastHitBy credits the last shooter for any other kind of damage.
function Entities.damage(record: Record, amount: number): number
	if not record.alive then
		return record.health
	end
	local by = record.lastHitBy
	-- (a burn or poison a departed player left still ticks: no share for them)
	if record.reward and by and by.Parent ~= nil then
		-- Only what it had left counts: an overkill isn't a bigger share.
		record.hurtBy[by] = (record.hurtBy[by] or 0) + math.min(amount, record.health)
	end
	record.health = math.max(0, record.health - amount)
	record.model:SetAttribute("Health", record.health)
	if record.health <= 0 then
		record.alive = false
		if record.finalDeath == nil or record.finalDeath(record) then
			creditKill(record)
		end
	end
	return record.health
end

-- Back to full health, leaving `alive` as it is: a creature that heals
-- while hidden (a tarantula in its burrow) stays out of reach. keepCredit:
-- the next phase of the same fight (the Judge's hall), so whoever fought
-- the first half shares the kill; otherwise a full heal starts a new fight.
-- TODO: let setTargetable own "hidden" so restore can't unhide a creature;
-- then heal folds into restore (Judge and Tarantulas each write alive today).
function Entities.heal(record: Record, keepCredit: boolean?)
	record.health = record.maxHealth
	if keepCredit then
		record.fightHealth += record.maxHealth -- another phase's pool in the same fight
	else
		table.clear(record.hurtBy)
		record.fightHealth = record.maxHealth
	end
	record.model:SetAttribute("Health", record.health)
end

-- Back to full health and alive (see heal for keepCredit).
function Entities.restore(record: Record, keepCredit: boolean?)
	Entities.heal(record, keepCredit)
	record.alive = true
end

-- A new most health, with the same share of it left (the snake boss grows
-- with the players fighting it: Server SnakeBoss, Shared SnakeBoss.GROUP).
function Entities.setMaxHealth(record: Record, maxHealth: number)
	maxHealth = math.max(math.round(maxHealth), 1)
	if record.alive then
		local share = if record.maxHealth > 0 then record.health / record.maxHealth else 1
		record.health = math.clamp(math.round(maxHealth * share), 1, maxHealth)
	end
	record.fightHealth = math.max(1, record.fightHealth + maxHealth - record.maxHealth)
	record.maxHealth = maxHealth
	record.model:SetAttribute("MaxHealth", record.maxHealth)
	record.model:SetAttribute("Health", record.health)
end

-- Whether bullets can hit it (its hitboxes answer raycasts).
function Entities.setTargetable(record: Record, on: boolean)
	for _, part in record.hitboxes do
		part.CanQuery = on
	end
end

-- Every record's model. Bullets skip these and hit the hitboxes instead. A new list
-- each call: callers may add to it (NpcGround.worldParams does).
function Entities.bodies(): { Instance }
	local list = {}
	for _, record in records do
		table.insert(list, record.model)
	end
	return list
end

-- Every living record whose root is within `radius` studs of `position`
-- (for area effects: a Brand, later dynamite).
function Entities.within(position: Vector3, radius: number): { Record }
	local list = {}
	for _, record in records do
		if record.alive and (record.root.Position - position).Magnitude <= radius then
			table.insert(list, record)
		end
	end
	return list
end

function Entities.living(): { Record }
	local list = {}
	for _, record in records do
		if record.alive then
			table.insert(list, record)
		end
	end
	return list
end

function Entities.livingCount(): number
	local count = 0
	for _, record in records do
		if record.alive then
			count += 1
		end
	end
	return count
end

-- Each listener runs in its own thread. Returns a function that stops it.
function Entities.onKilled(fn: (Kill) -> ()): () -> ()
	table.insert(killListeners, fn)
	return function()
		local index = table.find(killListeners, fn)
		if index then
			table.remove(killListeners, index)
		end
	end
end

function Entities.remove(record: Record)
	records[record.id] = nil
	table.clear(record.hurtBy)
	for _, part in record.hitboxes do
		byHitbox[part] = nil
		part:Destroy()
	end
end

function Entities.init(_registry)
	hitboxFolder = Instance.new("Folder")
	hitboxFolder.Name = "Hitboxes"
	hitboxFolder.Parent = Workspace
end

function Entities.start()
	Players.PlayerRemoving:Connect(function(player)
		for _, record in records do
			record.hurtBy[player] = nil
			if record.lastHitBy == player then
				record.lastHitBy = nil
			end
		end
	end)
end

return Entities
