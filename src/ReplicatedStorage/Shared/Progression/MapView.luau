--!strict
--[[
	MapView: what the Map page works out before it draws. Pure rules for
	Client MapController.

	The map picture covers the whole territory (Tables/WorldMap), north up. A
	"fraction" is a spot on it, 0..1 from the west and north edges. A View is
	what the page's window shows: the picture drawn `size` px square, with the
	fraction (cx, cy) in the middle of a w x h window.

	  MapView.read(data) -> { places, pinned? }, problems
	      the server's Map data (FoundPlaces rows and the pinned place's id) as
	      Places, in map order; what it can't use is listed in `problems`
	  MapView.fraction(x, z) -> fx, fz
	  MapView.view(size, w, h, cx, cy) -> View   held so the window never leaves
	                                             a picture larger than it
	  MapView.project(view, fx, fz) -> px, py    in the window
	  MapView.heading(dx, dz) -> "north-east"
	  MapView.bearing(dx, dz) -> degrees clockwise from north
	  MapView.scaleBar(size) -> metres, px
	  MapView.clip(x1, y1, x2, y2, w, h) -> the part of a line inside the window
	  MapView.dashes(x1, y1, x2, y2, on, off, w, h) -> { Dash }
	  MapView.rotatedFits(x, y, boxW, boxH, degrees, w, h) -> boolean
]]

local Places = require(script.Parent.Parent.Tables.Places)
local WorldMap = require(script.Parent.Parent.Tables.WorldMap)
local Format = require(script.Parent.Parent.Util.Format)

export type State = { places: { Places.Place }, pinned: Places.Place? }
export type View = { size: number, cx: number, cy: number, w: number, h: number }
-- A dash's middle, length and turn (degrees clockwise), in window px.
export type Dash = { x: number, y: number, length: number, angle: number }

local MapView = {}

local WEST = WorldMap.CENTRE_X - WorldMap.SIZE / 2
local NORTH = WorldMap.CENTRE_Z - WorldMap.SIZE / 2
local HEADINGS = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }
local SCALE_STEPS = { 50, 100, 250, 500, 1000, 2000 } -- metres
local SCALE_MIN_PX = 56 -- the shortest scale bar still easy to read

function MapView.read(data: any): (State, { string })
	local state: State = { places = {}, pinned = nil }
	if type(data) ~= "table" or type(data.places) ~= "table" then
		return state, { "no places list" }
	end
	local found: { [string]: boolean } = {}
	local problems = {}
	for _, row in data.places do
		local id = type(row) == "table" and row.place
		if type(id) == "string" and Places.byId[id] then
			found[id] = true
		else
			table.insert(problems, `unknown place '{tostring(id)}'`)
		end
	end
	for _, place in Places.list do
		if found[place.id] then
			table.insert(state.places, place)
		end
	end
	local pin = data.waypoint
	if pin ~= nil then
		if type(pin) == "string" and found[pin] then
			state.pinned = Places.byId[pin]
		else
			table.insert(problems, `waypoint '{tostring(pin)}' is not a found place`)
		end
	end
	return state, problems
end

function MapView.fraction(x: number, z: number): (number, number)
	return (x - WEST) / WorldMap.SIZE, (z - NORTH) / WorldMap.SIZE
end

local function held(at: number, size: number, span: number): number
	if size <= span then
		return 0.5
	end
	local edge = span / 2 / size
	return math.clamp(at, edge, 1 - edge)
end

function MapView.view(size: number, w: number, h: number, cx: number, cy: number): View
	return { size = size, w = w, h = h, cx = held(cx, size, w), cy = held(cy, size, h) }
end

function MapView.project(view: View, fx: number, fz: number): (number, number)
	return view.w / 2 + (fx - view.cx) * view.size, view.h / 2 + (fz - view.cy) * view.size
end

function MapView.bearing(dx: number, dz: number): number
	return math.deg(math.atan2(dx, -dz)) % 360
end

function MapView.heading(dx: number, dz: number): string
	local step = 360 / #HEADINGS
	return HEADINGS[math.floor(MapView.bearing(dx, dz) / step + 0.5) % #HEADINGS + 1]
end

function MapView.scaleBar(size: number): (number, number)
	local metresAcross = WorldMap.SIZE * Format.METRES_PER_STUD / size -- per picture px
	local chosen = SCALE_STEPS[#SCALE_STEPS]
	for _, metres in SCALE_STEPS do
		if metres / metresAcross >= SCALE_MIN_PX then
			chosen = metres
			break
		end
	end
	return chosen, chosen / metresAcross
end

-- The share (0..1) of the line from (x1, y1) that lies inside the window, as from and to.
local function span(x1: number, y1: number, dx: number, dy: number, w: number, h: number): (number?, number?)
	local from, to = 0, 1
	for _, side in { { -dx, x1 }, { dx, w - x1 }, { -dy, y1 }, { dy, h - y1 } } do
		local rate, room = side[1], side[2]
		if rate == 0 then
			if room < 0 then
				return nil, nil
			end
		elseif rate < 0 then
			from = math.max(from, room / rate)
		else
			to = math.min(to, room / rate)
		end
	end
	if from >= to then
		return nil, nil
	end
	return from, to
end

function MapView.clip(x1: number, y1: number, x2: number, y2: number, w: number, h: number): (number?, number?, number?, number?)
	local dx, dy = x2 - x1, y2 - y1
	local from, to = span(x1, y1, dx, dy, w, h)
	if from == nil or to == nil then
		return nil, nil, nil, nil
	end
	return x1 + dx * from, y1 + dy * from, x1 + dx * to, y1 + dy * to
end

-- The dashes keep their places along the whole line, so they don't crawl as the map is panned.
function MapView.dashes(x1: number, y1: number, x2: number, y2: number, on: number, off: number, w: number, h: number): { Dash }
	assert(on > 0 and off >= 0, "MapView.dashes: a dash needs a length")
	local out = {}
	local dx, dy = x2 - x1, y2 - y1
	local length = math.sqrt(dx * dx + dy * dy)
	local from, to = span(x1, y1, dx, dy, w, h)
	if from == nil or to == nil or length == 0 then
		return out
	end
	local angle = math.deg(math.atan2(dy, dx))
	local period = on + off
	local start = math.floor(from * length / period) * period
	while start < to * length do
		local a = math.max(start, from * length)
		local b = math.min(start + on, to * length)
		if b > a then
			local middle = (a + b) / 2 / length
			table.insert(out, { x = x1 + dx * middle, y = y1 + dy * middle, length = b - a, angle = angle })
		end
		start += period
	end
	return out
end

-- Roblox doesn't clip turned labels, so the page shows one only when all of it is inside.
function MapView.rotatedFits(x: number, y: number, boxW: number, boxH: number, degrees: number, w: number, h: number): boolean
	local c, s = math.abs(math.cos(math.rad(degrees))), math.abs(math.sin(math.rad(degrees)))
	local halfW, halfH = (boxW * c + boxH * s) / 2, (boxW * s + boxH * c) / 2
	return x - halfW >= 0 and y - halfH >= 0 and x + halfW <= w and y + halfH <= h
end

return table.freeze(MapView)
