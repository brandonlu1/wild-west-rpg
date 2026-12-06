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
	  Entities.restore(record)       back to full health
	  Entities.setMaxHealth(r, n)    a new most health, its share of health kept
	  Entities.setTargetable(r, on)  hitboxes answer raycasts, or don't
	  Entities.bodies()              every record's model, for raycasts to skip
	  Entities.within(pos, radius)   every living record that close, for area effects
	  Entities.remove(record)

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

local Workspace = game:GetService("Workspace")

local Entities = {}

export type Record = {
	id: number,
	model: Model,
	root: BasePart,
	name: string,
	level: number,
	rank: string, -- "mob", "elite", "boss"
	health: number,
	maxHealth: number,
	alive: boolean,
	lastHitBy: Player?, -- who fired the latest hit (DamageChain sets it before onHit)
	knockback: number, -- studs a second a hit shoves it (0: none)
	hitboxes: { BasePart },
	weakPoints: { BasePart }, -- boxes a shot finds even a little inside another of its boxes (weakPointAlong)
	onDeath: ((Record) -> ())?,
	onHit: ((Record, string, number, Player?) -> ())?, -- after each hit that lands (DamageChain): the zone hit ("Head" or "Body"), the damage and who shot it
	armor: ((Record, string, number) -> number)?, -- before each hit (DamageChain): the damage it takes from `amount` on that zone
}

local WEAK_DEPTH = 3 -- studs past where a shot meets a record's box that it still finds one of its weak points

local BODY = { size = Vector3.new(2.6, 4.2, 1.6), offset = CFrame.new(0, -0.9, 0) }
local HEAD = { size = Vector3.new(1.5, 1.5, 1.5), offset = CFrame.new(0, 1.65, 0) }

local records: { [number]: Record } = {}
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

-- info: name, level, maxHealth, and optionally rank, knockback, onDeath, onHit, armor and shapes.
function Entities.add(
	model: Model,
	info: {
		name: string,
		level: number,
		maxHealth: number,
		rank: string?,
		knockback: number?,
		onDeath: ((Record) -> ())?,
		onHit: ((Record, string, number, Player?) -> ())?,
		armor: ((Record, string, number) -> number)?,
		-- Hitboxes other than the standard Body and Head (a monster's size):
		-- each a name (its zone), a size and an offset from the root; `weak`
		-- marks a weak point that may sit inside a bigger box (weakPointAlong).
		shapes: { { name: string, size: Vector3, offset: CFrame, weak: boolean? } }?,
	}
): Record?
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	nextId += 1
	local record: Record = {
		id = nextId,
		model = model,
		root = root,
		name = info.name,
		level = info.level,
		rank = info.rank or "mob",
		health = info.maxHealth,
		maxHealth = info.maxHealth,
		alive = true,
		knockback = info.knockback or 0,
		hitboxes = {},
		weakPoints = {},
		onDeath = info.onDeath,
		onHit = info.onHit,
		armor = info.armor,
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

-- Takes `amount` health off. Returns the health left; at zero the record is no longer alive.
function Entities.damage(record: Record, amount: number): number
	if not record.alive then
		return record.health
	end
	record.health = math.max(0, record.health - amount)
	record.model:SetAttribute("Health", record.health)
	if record.health <= 0 then
		record.alive = false
	end
	return record.health
end

function Entities.restore(record: Record)
	record.health = record.maxHealth
	record.alive = true
	record.model:SetAttribute("Health", record.health)
end

-- A new most health, with the same share of it left (the snake boss grows
-- with the players fighting it: Server SnakeBoss, Shared SnakeBoss.GROUP).
function Entities.setMaxHealth(record: Record, maxHealth: number)
	maxHealth = math.max(math.round(maxHealth), 1)
	if record.alive then
		local share = if record.maxHealth > 0 then record.health / record.maxHealth else 1
		record.health = math.clamp(math.round(maxHealth * share), 1, maxHealth)
	end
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

-- Every record's model. Bullets skip these and hit the hitboxes instead.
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

function Entities.remove(record: Record)
	records[record.id] = nil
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

function Entities.start() end

return Entities
