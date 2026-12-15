--!strict
--[[
	TrainRide.Cutscene: boarding, told in the maroon coach of the train copy.
	The camera sits in the aisle at a seat; the conductor (Tables.Railway
	CONDUCTOR) walks down from the far door calling for tickets, stops by the
	rider, punches the ticket and says where they get off. The camera pushes
	in a little for the punch.

	Points are in the world train's frame (TrainCopy.at): the coach's aisle
	runs along +x from about 40 to 104 studs, its floor 4.6 studs under the
	pivot.

	  Cutscene.new(copy, toName) -> Cutscene
	  cut.LENGTH                            seconds it runs, unskipped
	  cut.at(seconds) -> (CFrame, speaker, line)   the shot at that moment
	  cut.destroy()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(ReplicatedStorage.Shared.Tables.Railway)
local NpcBody = require(ReplicatedStorage.Shared.Avatar.NpcBody)
local TrainCopy = require(script.Parent.TrainCopy)

export type Cutscene = {
	LENGTH: number,
	at: (seconds: number) -> (CFrame, string, string),
	destroy: () -> (),
}

local Cutscene = {}

local FLOOR = -4.6
local EYE = Vector3.new(42, 0.5, 0) -- a seat's eye height, at the aisle's near end
local LOOK = Vector3.new(60, 0.2, 0)
local PUSHED_EYE = Vector3.new(45, 0.4, 0.6)
local WALK_FROM = 97 -- the coach's far door
local WALK_TO = 49 -- beside the rider's seat
local WALK_SPEED = 6.5 -- studs a second, an easy stroll
local PUNCH_SECONDS = 3.2
local PUSH_SECONDS = 0.8
local ART_WAIT = 2

local WALK = "rbxassetid://180426354" -- Roblox's R6 walk (the classic Animate script's)
local walkAnimation = Instance.new("Animation")
walkAnimation.AnimationId = WALK

local function ease(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function Cutscene.new(copy: TrainCopy.TrainCopy, toName: string): Cutscene
	local walkSeconds = (WALK_FROM - WALK_TO) / WALK_SPEED
	local length = walkSeconds + PUNCH_SECONDS

	local function feetAt(x: number): CFrame
		local at = copy.at(Vector3.new(x, FLOOR, 0))
		local toward = copy.at(Vector3.new(x - 1, FLOOR, 0)) -- he walks toward the rider, down local -x
		return CFrame.lookAt(at, toward)
	end

	local start = feetAt(WALK_FROM)
	local conductor = NpcBody.build(Data.CONDUCTOR.npc, start)
	local feetToPivot = start:ToObjectSpace(conductor:GetPivot())
	conductor.Parent = copy.model
	task.spawn(function()
		if NpcBody.ready(ART_WAIT) and conductor.Parent then
			NpcBody.dress(conductor, Data.CONDUCTOR.npc)
		end
	end)
	local walking: AnimationTrack? = nil
	local humanoid = conductor:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator then
		walking = (animator :: Animator):LoadAnimation(walkAnimation)
		;(walking :: AnimationTrack):Play()
	end

	local punchLine = string.format(Data.CONDUCTOR.punch, toName)
	return {
		LENGTH = length,
		at = function(seconds: number): (CFrame, string, string)
			local walked = math.min(seconds, walkSeconds)
			conductor:PivotTo(feetAt(WALK_FROM - walked * WALK_SPEED) * feetToPivot)
			local arrived = seconds >= walkSeconds
			if walking and arrived and walking.IsPlaying then
				walking:Stop(0.25)
			end
			local push = if arrived then ease((seconds - walkSeconds) / PUSH_SECONDS) else 0
			local eye = copy.at(EYE:Lerp(PUSHED_EYE, push))
			local look = copy.at(LOOK)
			return CFrame.lookAt(eye, look), Data.CONDUCTOR.speaker, if arrived then punchLine else Data.CONDUCTOR.call
		end,
		destroy = function()
			conductor:Destroy()
		end,
	}
end

return Cutscene
