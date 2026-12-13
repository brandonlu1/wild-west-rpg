--!strict
--[[
	BearTraps (server): the bear trap (design p5; T46). Set where the player
	stands, it holds the first creature to step in: a status-effect Stun, then a
	limp (Slow), by the creature's rank (Tables.Tools `trap`). A boss is only
	slowed. A sprung trap closes, stays shut while it holds and is gone; the
	trap in the player's bag is never used up.

	One player may have `limit` set; one more takes up their oldest. The owner
	can take up an armed one. All of theirs go when they leave or the trap
	leaves their bag.

	Creatures (Entities records) only: player zones aren't built.

	Creatures' parts never touch anything (Util.NpcHull), so a few times a
	second each armed trap looks for who stands on it (Placement.steppedIn).

	Flow: Tools (onPlace) -> BearTraps -> StatusEffects -> Util.NpcStatus
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BoxProp = require(ReplicatedStorage.Shared.Util.BoxProp)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local Placement = require(ReplicatedStorage.Shared.Tools.Placement)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)

local BearTraps = {}

BearTraps.Needs = { "Tools", "Inventory", "UiBridge", "StatusEffects", "Entities" }

local KEY = "BearTrap"
local SPEC = ToolTable[KEY].trap :: ToolTable.Trap
local SHUT_PROP = "beartrap_shut"
local CHECK = 0.1 -- seconds between looks
local SEARCH = 30 -- studs round a trap a creature's root is looked for: past the biggest body
local SNAP_SHOWN = 2 -- seconds a shut trap stays when it held nothing (a boss walks on)

for typeName, row in NpcTypes :: { [string]: any } do
	assert(SPEC.catch[row.rank], `BearTraps: no catch for {typeName}'s rank "{row.rank}" (Tables.Tools)`)
end

type Trap = { owner: Player, model: Model, frame: CFrame }

local services
local armed: { [Player]: { Trap } } = {} -- each player's, oldest first
local folder: Folder
local sinceCheck = 0

local function buildModel(prop: string, frame: CFrame): Model
	local model = BoxProp.build(prop, (TestKit.props :: any)[prop])
	model:PivotTo(frame)
	model.Parent = folder
	return model
end

-- Takes the trap out of its owner's armed ones; false if it wasn't among them.
local function disarm(trap: Trap): boolean
	local list = armed[trap.owner]
	local index = list and table.find(list, trap)
	if not (list and index) then
		return false
	end
	table.remove(list, index)
	if #list == 0 then
		armed[trap.owner] = nil
	end
	return true
end

local function takeUp(trap: Trap)
	if disarm(trap) then
		trap.model:Destroy()
	end
end

local function takeUpAll(player: Player)
	for _, trap in table.clone(armed[player] or {}) do
		takeUp(trap)
	end
end

local function set(player: Player, site: any)
	local oldest = armed[player] and armed[player][1]
	if oldest and #armed[player] >= SPEC.limit then
		takeUp(oldest)
		services.UiBridge.toast(player, `Only {SPEC.limit} traps at once: took up your oldest`)
	end
	local model: Model = services.Tools.buildPiece(site, 1)
	local trap: Trap = { owner = player, model = model, frame = site.frames[1] }
	armed[player] = armed[player] or {}
	table.insert(armed[player], trap)
	local plate = model:FindFirstChildWhichIsA("BasePart") :: BasePart
	services.Tools.ownerPrompt(player, plate, "Take up", "Bear trap", function()
		takeUp(trap)
	end)
	model.Parent = folder
end

local function prepare(player: Player, site: any): ((() -> ())?, string?)
	return function()
		set(player, site)
	end, nil
end

-- Closes on the creature. False if it shrugs the trap off (a stun too soon
-- after the last one), and the trap stays armed.
local function spring(trap: Trap, record: any): boolean
	local catch = SPEC.catch[record.rank]
	local status = services.StatusEffects
	if catch.hold then
		if not status.apply(record, "Stun", { duration = catch.hold }) then
			return false
		end
		status.apply(record, "Slow", { duration = catch.hold + catch.slow }) -- the limp after
	elseif not status.apply(record, "Slow", { duration = catch.slow }) then
		return false
	end
	disarm(trap)
	trap.model:Destroy()
	local shut = buildModel(SHUT_PROP, trap.frame)
	task.delay(if catch.hold then catch.hold else SNAP_SHOWN, shut.Destroy, shut)
	return true
end

local function treads(trap: Trap, record: any): boolean
	local humanoid = record.model:FindFirstChildOfClass("Humanoid")
	local hipHeight = if humanoid then humanoid.HipHeight else 0
	return Placement.steppedIn(trap.frame.Position, SPEC.radius, record.root.Position, record.root.Size, hipHeight)
end

local function look(trap: Trap)
	for _, record in services.Entities.within(trap.frame.Position, SEARCH) do
		if treads(trap, record) and spring(trap, record) then
			return
		end
	end
end

local function step(dt: number)
	sinceCheck += dt
	if sinceCheck < CHECK or next(armed) == nil then
		return
	end
	sinceCheck = 0
	local all: { Trap } = {} -- springing a trap edits the lists
	for _, list in armed do
		table.move(list, 1, #list, #all + 1, all)
	end
	for _, trap in all do
		look(trap)
	end
end

local function onInventoryChanged(player: Player)
	if armed[player] and services.Inventory.carries(player, KEY) < 1 then
		takeUpAll(player)
	end
end

function BearTraps.init(registry)
	services = registry
	services.Tools.onPlace(KEY, prepare)
end

function BearTraps.start()
	folder = Instance.new("Folder")
	folder.Name = "BearTraps"
	folder.Parent = Workspace
	services.Inventory.onChanged(onInventoryChanged)
	Players.PlayerRemoving:Connect(takeUpAll)
	RunService.Heartbeat:Connect(step)
end

return BearTraps
