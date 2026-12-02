--!strict
--[[
	GroundRay

	Where a monster's foot meets the ground, for the client renderers that
	plant legs (CanineRenderer, ScorpionRenderer).

	Only solid world counts: the ray passes through anything players can walk
	through (RespectCanCollide), which skips every entity's hitboxes, zone
	volumes and effects, and it skips the monster's own model and every
	player's character. (The wolves' rays stopped on top of their own body
	hitbox, which sits in Workspace.Hitboxes outside the model, so their paws
	were planted up there: legs reaching up over the back and the wolf
	floating, user 2026-12-01.)

	  local ray = GroundRay.new(model)
	  local y = ray:y(point)   -- the ground under `point`, or point.Y if none
	  ray:y(point, 40)          -- looking further down (how high something is)
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local REFRESH = 1 -- seconds between refreshes of the skip list (characters come and go)
local UP = 6 -- the ray starts this far above the point
local DOWN = 20 -- and reaches this far

export type GroundRay = {
	model: Instance,
	params: RaycastParams,
	refreshed: number,
	y: (self: GroundRay, point: Vector3, down: number?) -> number,
}

local GroundRay = {}
GroundRay.__index = GroundRay

local function refresh(self: GroundRay)
	local skip: { Instance } = { self.model }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	self.params.FilterDescendantsInstances = skip
	self.refreshed = os.clock()
end

function GroundRay.new(model: Instance): GroundRay
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local self = setmetatable({ model = model, params = params, refreshed = 0 }, GroundRay) :: any
	refresh(self)
	return self
end

function GroundRay.y(self: GroundRay, point: Vector3, down: number?): number
	if os.clock() - self.refreshed > REFRESH then
		refresh(self)
	end
	local hit = Workspace:Raycast(point + Vector3.new(0, UP, 0), Vector3.new(0, -(down or DOWN), 0), self.params)
	return if hit then hit.Position.Y else point.Y
end

return GroundRay
