--!strict
--[[
	Look.Apply: puts LookTuning on Lighting, its effects and the Terrain's
	clouds.

	  Apply.filter(filter, layers)  the always-on filter (once, at start)
	  Apply.time(times, hour)       the light for `hour`, blended between the
	                                two keyframes around it; sets ClockTime too

	What it owns:
	  ColorCorrectionEffect  only the one named "LookGrade" (made if missing).
	                         Hit effects (Feel.ImpactFrame) and Brands
	                         (DeadMansHandArt) add colour corrections of their
	                         own at run time; those are never touched. The
	                         place's first grade was named "Filter"; it is
	                         taken over when there is no LookGrade.
	  Atmosphere, Bloom, SunRays, ColorGrading, Clouds
	                         the first of its class (made if missing). Nothing
	                         else in the game makes these, and two blooms would
	                         stack.
	DepthOfField and the Sky are left as the place has them.

	No requires and no `script`, so the same code can run from Studio's command
	bar in Edit mode to show the look while building.
]]

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

export type Targets = { [string]: any }

local Apply = {}

-- Sections that are effects: switching the layer off disables the instance.
local EFFECTS = { "grade", "bloom", "sunRays", "tone", "clouds" }
-- Filter sections whose keys are property names (the vignette is not one).
local FILTER = { "lighting", "atmosphere", "grade", "bloom", "tone", "clouds" }
-- Keyframe sections.
local LIGHT = { "lighting", "atmosphere", "sunRays" }

local cache: Targets? = nil

local function child(parent: Instance, className: string, name: string, byClass: boolean, oldName: string?): Instance
	local found = parent:FindFirstChild(name)
	if found and found.ClassName == className then
		return found
	end
	if oldName then
		local old = parent:FindFirstChild(oldName)
		if old and old.ClassName == className then
			old.Name = name
			return old
		end
	end
	if byClass then
		local first = parent:FindFirstChildOfClass(className)
		if first then
			return first
		end
	end
	local made = Instance.new(className)
	made.Name = name
	made.Parent = parent
	return made
end

-- Every instance the look sets, found or made (kept until one is removed).
function Apply.targets(): Targets
	local known = cache
	if known then
		local whole = true
		for key, instance in known do
			if key ~= "lighting" and instance.Parent == nil then
				whole = false
				break
			end
		end
		if whole then
			return known
		end
	end
	local made = {
		lighting = Lighting,
		atmosphere = child(Lighting, "Atmosphere", "Atmosphere", true),
		grade = child(Lighting, "ColorCorrectionEffect", "LookGrade", false, "Filter"),
		bloom = child(Lighting, "BloomEffect", "LookBloom", true),
		sunRays = child(Lighting, "SunRaysEffect", "LookSunRays", true),
		tone = child(Lighting, "ColorGradingEffect", "LookTone", true),
		clouds = child(Workspace.Terrain, "Clouds", "LookClouds", true),
	}
	cache = made
	return made
end

function Apply.filter(filter: { [string]: any }, layers: { [string]: boolean })
	local targets = Apply.targets()
	for _, name in EFFECTS do
		targets[name].Enabled = layers[name] ~= false
	end
	for _, section in FILTER do
		local instance = targets[section]
		for prop, value in filter[section] or {} do
			instance[prop] = value
		end
	end
end

-- The keyframes before and after `hour` and how far between them (0 to 1, eased).
function Apply.around(times: { any }, hour: number): (any, any, number)
	local count = #times
	local after = 1
	while after <= count and times[after].hour <= hour do
		after += 1
	end
	local a = times[(after - 2) % count + 1]
	local b = times[(after - 1) % count + 1]
	local span = (b.hour - a.hour) % 24
	if span == 0 then
		span = 24
	end
	local t = math.clamp(((hour - a.hour) % 24) / span, 0, 1)
	return a, b, t * t * (3 - 2 * t)
end

local function mix(from: any, to: any, t: number): any
	local kind = typeof(to)
	if kind == "number" then
		return from + (to - from) * t
	elseif kind == "Color3" then
		return from:Lerp(to, t)
	end
	return if t < 0.5 then from else to
end

function Apply.time(times: { any }, hour: number)
	local targets = Apply.targets()
	local a, b, t = Apply.around(times, hour)
	Lighting.ClockTime = hour
	for _, section in LIGHT do
		local instance = targets[section]
		local to = b.light[section]
		for prop, from in a.light[section] do
			instance[prop] = mix(from, to[prop], t)
		end
	end
end

return Apply
