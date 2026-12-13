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

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local Placement = require(ReplicatedStorage.Shared.Tools.Placement)
local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)

local BearTraps = {}

BearTraps.Needs = { "Tools", "UiBridge", "StatusEffects", "Entities" }

local KEY = "BearTrap"
local SPEC = ToolTable[KEY].trap :: ToolTable.Trap
local SHUT_PROP = "beartrap_shut"
local CHECK = 0.1 -- seconds between looks
local SEARCH = 30 -- studs from a trap past which no body, however big, can be on it
local SNAP_SHOWN = 2 -- seconds a shut trap stays when it held nothing (a boss walks on)

for typeName, row in NpcTypes :: { [string]: any } do
	assert(SPEC.catch[row.rank], `BearTraps: no catch for {typeName}'s rank "{row.rank}" (Tables.Tools)`)
end

type Trap = { owner: Player, model: Model, frame: CFrame }

local services
local armed: { [Player]: { Trap } } = {} -- each player's, oldest first
local folder: Folder
local sinceCheck = 0

local function takeUp(trap: Trap)
	local list = armed[trap.owner]
	local index = list and table.find(list, trap)
	if not (list and index) then
		return
	end
	table.remove(list, index)
	if #list == 0 then
		armed[trap.owner] = nil
	end
	trap.model:Destroy()
end

local function takeUpAll(player: Player)
	for _, trap in armed[player] or {} do
		trap.model:Destroy()
	end
	armed[player] = nil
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
	takeUp(trap)
	local shut: Model = services.Tools.buildProp(SHUT_PROP, trap.frame)
	shut.Parent = folder
	task.delay(catch.hold or SNAP_SHOWN, shut.Destroy, shut)
	return true
end

local function treads(trap: Trap, record: any, position: Vector3): boolean
	if (position - trap.frame.Position).Magnitude > SEARCH then
		return false
	end
	local humanoid = record.model:FindFirstChildOfClass("Humanoid")
	local hipHeight = if humanoid then humanoid.HipHeight else 0
	return Placement.steppedIn(trap.frame.Position, SPEC.radius, position, record.root.Size, hipHeight)
end

local function step(dt: number)
	sinceCheck += dt
	if sinceCheck < CHECK or next(armed) == nil then
		return
	end
	sinceCheck = 0
	local living = services.Entities.living()
	local positions = table.create(#living) -- read once a look, however many traps
	for i, record in living do
		positions[i] = record.root.Position
	end
	for _, list in armed do
		for _, trap in table.clone(list) do -- springing a trap edits its list
			for i, record in living do
				if treads(trap, record, positions[i]) and spring(trap, record) then
					break
				end
			end
		end
	end
end

function BearTraps.init(registry)
	services = registry
	services.Tools.onPlace(KEY, { setDown = set, clear = takeUpAll })
end

function BearTraps.start()
	folder = Instance.new("Folder")
	folder.Name = "BearTraps"
	folder.Parent = Workspace
	RunService.Heartbeat:Connect(step)
end

return BearTraps
