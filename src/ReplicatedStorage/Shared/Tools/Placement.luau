--!strict
--[[
	Tools.Placement: the rules of tools used where the player stands (the camp
	kit and the bear trap), apart from any instance so they can be tested alone.
	Services/World/Tools runs them; Camps and BearTraps build on them.

	What a use clip leaves on the ground (its props whose last spot is
	"ground:...") is what gets placed, where and when the clip puts it, so the
	placed things line up with the animation.
]]

local PropSpot = require(script.Parent.Parent.Util.PropSpot)

local Placement = {}

Placement.REACH = 8 -- studs the player may drift from the spot before the tool is down
local STAND_SLACK = 1.5 -- studs more than standing height to the ground still counts as on it
local PROBE_UP = 3 -- a piece's ground ray starts this far over the player's ground
local PROBE_DOWN = 6 -- and reaches this far
local MIN_NORMAL_Y = 0.85 -- about 30 degrees: steeper and it slides off
local CLEAR_HEIGHT = 1 -- studs over the ground walls are looked for
local CLEARANCE = 1.5 -- studs past a piece's middle that must be clear too: half the longest piece
local TRAP_STEP = 2 -- studs a creature's feet may be above or below a trap and still tread on it

export type Piece = {
	prop: string, -- Tables.TestKit.props
	at: number, -- seconds into the use clip it is set down
	x: number, -- from the player, studs to their right
	lift: number, -- over its own ground
	z: number, -- -Z is ahead
	yaw: number, -- degrees from the player's facing
}

-- What a ray met. `firm`: terrain or something anchored, not water.
export type Hit = { position: Vector3, normal: Vector3, firm: boolean }
export type Cast = (from: Vector3, reach: Vector3) -> Hit? -- a ray from `from` to `from + reach`

-- The props a clip leaves on the ground, in the order it sets them down.
function Placement.pieces(clip: { props: { { any } } }): { Piece }
	local pieces: { Piece } = {}
	for _, entry in clip.props do
		local prop, timeline = entry[1], entry[2]
		local last = timeline[#timeline]
		local x, lift, z, yaw = PropSpot.ground(last[2])
		if x then
			table.insert(pieces, { prop = prop, at = last[1], x = x, lift = lift :: number, z = z :: number, yaw = yaw :: number })
		end
	end
	table.sort(pieces, function(a: Piece, b: Piece)
		return a.at < b.at
	end)
	return pieces
end

-- The ground under `from`, if it is firm and level enough to set something on.
local function footing(cast: Cast, from: Vector3, depth: number): Hit?
	local hit = cast(from, Vector3.new(0, -depth, 0))
	if hit and hit.firm and hit.normal.Y >= MIN_NORMAL_Y then
		return hit
	end
	return nil
end

-- Whether nothing solid stands between the player's spot and the piece: a ray
-- down from inside a wall passes through it, so the ground alone can't tell.
local function clearTo(cast: Cast, anchor: CFrame, ground: Vector3): boolean
	local lift = Vector3.new(0, CLEAR_HEIGHT, 0)
	local along = ground - anchor.Position
	return cast(anchor.Position + lift, along + along.Unit * CLEARANCE) == nil
end

-- The spot under the player, turned the way they face: nil unless they stand
-- on firm, level enough ground. `standHeight` is their root's height over it.
function Placement.anchor(cast: Cast, rootPosition: Vector3, look: Vector3, standHeight: number): CFrame?
	local hit = footing(cast, rootPosition, standHeight + STAND_SLACK)
	if not hit then
		return nil
	end
	local ground = Vector3.new(rootPosition.X, hit.position.Y, rootPosition.Z)
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(0, 0, -1)
	end
	return CFrame.lookAt(ground, ground + flat.Unit)
end

-- Where each piece sits, each on its own patch of ground; nil if any has none
-- or something is in the way.
function Placement.frames(cast: Cast, anchor: CFrame, pieces: { Piece }): { CFrame }?
	local frames = {}
	for i, piece in pieces do
		local over = anchor * Vector3.new(piece.x, 0, piece.z)
		local hit = footing(cast, over + Vector3.new(0, PROBE_UP, 0), PROBE_DOWN)
		if not hit or not clearTo(cast, anchor, hit.position) then
			return nil
		end
		local position = Vector3.new(over.X, hit.position.Y + piece.lift, over.Z)
		frames[i] = CFrame.new(position) * anchor.Rotation * CFrame.Angles(0, math.rad(piece.yaw), 0)
	end
	return frames
end

-- Whether the player is still close enough to the spot to finish setting down.
function Placement.inReach(anchor: CFrame, rootPosition: Vector3): boolean
	local offset = rootPosition - anchor.Position
	return Vector3.new(offset.X, 0, offset.Z).Magnitude <= Placement.REACH
end

-- Whether a creature's footprint is over the trap: its root's box and the
-- height its Humanoid stands it at.
function Placement.steppedIn(
	trap: Vector3,
	radius: number,
	rootPosition: Vector3,
	rootSize: Vector3,
	hipHeight: number
): boolean
	local offset = rootPosition - trap
	local halfWidth = math.min(rootSize.X, rootSize.Z) / 2
	if Vector3.new(offset.X, 0, offset.Z).Magnitude > radius + halfWidth then
		return false
	end
	local feet = rootPosition.Y - rootSize.Y / 2 - hipHeight
	return math.abs(feet - trap.Y) <= TRAP_STEP
end

return Placement
