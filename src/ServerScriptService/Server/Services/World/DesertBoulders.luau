--!strict
--[[
	DesertBoulders (server)
	The Boulders lying in the desert (Workspace.DesertRocks, placed by
	tools/terrain/place_rocks.luau: tag DesertRock, attribute Kind "Boulder")
	can be shot apart. Bullets wear one down (HEALTH x its scale; a pistol
	bullet does 22) and at nothing left it breaks along its painted cracks,
	then grows back out of the sand REGROW seconds later, once nobody stands
	where it was. (User 2026-12-03 asked for "an animation for the boulder
	breaking, both the single boulder and the boulders we have in the game";
	what breaks one and how soon it comes back were left open, so shooting
	and 90 seconds are placeholders.)

	Bullets reach it through Projectiles.addHitboxOwner, so the combat code
	is unchanged: a bullet that meets a Boulder comes here instead of making
	its own dust puff, and this sends the same "impact" Result for it. Brand
	blasts and thrown things don't break Boulders yet.

	Broken: the rock's parts are hidden (Transparency 1, no collide or query)
	and the model gets BrokeFrom (the last hit) and BrokeAt (server time).
	Back: the parts come back, BrokeAt and BrokeFrom are cleared and RiseAt
	is set. Each device draws the break and the regrowth from those
	(DesertRockRenderer); attributes travel with the rock, so no remotes.

	Architecture: the world (server side).
	Flow: Projectiles -> DesertBoulders -> rock attributes -> DesertRockRenderer
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)

local DesertBoulders = {}

DesertBoulders.Needs = { "Projectiles" }

local TAG = "DesertRock"
local HEALTH = 160 -- times the rock's scale (0.9 to 1.4): about 7 to 10 pistol bullets
local REGROW = 90 -- seconds before a broken Boulder grows back
local CLEAR = 4 -- studs past its footprint that must be empty for it to grow back
local RETRY = 5 -- seconds between tries while someone stands there

type Was = { transparency: number, collide: boolean, query: boolean }

type Rock = {
	model: Model,
	full: number,
	health: number,
	broken: boolean,
	parts: { [BasePart]: Was },
	radius: number,
}

local services
local rocks: { [Model]: Rock } = {}
local byPart: { [BasePart]: Rock } = {}

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function track(item: Instance)
	if not item:IsA("Model") or item:GetAttribute("Kind") ~= "Boulder" or rocks[item] then
		return
	end
	local parts: { [BasePart]: Was } = {}
	for _, part in item:GetDescendants() do
		if part:IsA("BasePart") then
			parts[part] = { transparency = part.Transparency, collide = part.CanCollide, query = part.CanQuery }
		end
	end
	local _, size = item:GetBoundingBox()
	local full = HEALTH * item:GetScale()
	local rock: Rock = {
		model = item,
		full = full,
		health = full,
		broken = false,
		parts = parts,
		radius = math.max(size.X, size.Z) / 2,
	}
	rocks[item] = rock
	for part in parts do
		byPart[part] = rock
	end
end

local function show(rock: Rock, shown: boolean)
	for part, was in rock.parts do
		part.Transparency = if shown then was.transparency else 1
		part.CanCollide = shown and was.collide
		part.CanQuery = shown and was.query
	end
end

local function someoneThere(rock: Rock): boolean
	local centre = rock.model:GetPivot().Position
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local offset = root.Position - centre
			if Vector3.new(offset.X, 0, offset.Z).Magnitude < rock.radius + CLEAR then
				return true
			end
		end
	end
	return false
end

local function regrow(rock: Rock)
	while rock.model.Parent and someoneThere(rock) do
		task.wait(RETRY)
	end
	if rock.model.Parent == nil then
		return
	end
	rock.health = rock.full
	rock.broken = false
	show(rock, true)
	rock.model:SetAttribute("BrokeAt", nil)
	rock.model:SetAttribute("BrokeFrom", nil)
	rock.model:SetAttribute("RiseAt", clock())
end

local function shatter(rock: Rock, from: Vector3)
	rock.broken = true
	show(rock, false)
	rock.model:SetAttribute("RiseAt", nil)
	rock.model:SetAttribute("BrokeFrom", from) -- before BrokeAt: devices read it when BrokeAt changes
	rock.model:SetAttribute("BrokeAt", clock())
	task.delay(REGROW, regrow, rock)
end

function DesertBoulders.init(registry)
	services = registry
end

function DesertBoulders.start()
	for _, item in CollectionService:GetTagged(TAG) do
		track(item)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(track)

	services.Projectiles.addHitboxOwner({
		find = function(part: Instance): (any, string?)
			local rock = byPart[part :: BasePart]
			if rock and not rock.broken then
				return rock, "Body"
			end
			return nil, nil
		end,
		hit = function(hit: { [string]: any })
			local rock = hit.target :: Rock
			Net.toNear("Results", { at = hit.position, also = { hit.shooter } }, { kind = "impact", position = hit.position })
			if rock.broken then
				return
			end
			rock.health -= hit.damage
			if rock.health <= 0 then
				shatter(rock, hit.position)
			end
		end,
	})
end

return DesertBoulders
