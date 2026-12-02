--!strict
--[[
	Look.Apply: puts a look (Shared.Tables.LookTuning) on Lighting, its
	effects and the Terrain's clouds, at once or as a fade.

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
	bar in Edit mode to show a look while building.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

export type Targets = { [string]: any }

local Apply = {}

-- Sections that are effects: switching the layer off disables the instance.
local EFFECTS = { "grade", "bloom", "sunRays", "tone", "clouds" }
-- Sections whose keys are property names.
local SECTIONS = { "lighting", "atmosphere", "grade", "bloom", "sunRays", "tone", "clouds" }

local fading: RBXScriptConnection? = nil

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

-- Every instance a look sets, found or made.
function Apply.targets(): Targets
	return {
		lighting = Lighting,
		atmosphere = child(Lighting, "Atmosphere", "Atmosphere", true),
		grade = child(Lighting, "ColorCorrectionEffect", "LookGrade", false, "Filter"),
		bloom = child(Lighting, "BloomEffect", "LookBloom", true),
		sunRays = child(Lighting, "SunRaysEffect", "LookSunRays", true),
		tone = child(Lighting, "ColorGradingEffect", "LookTone", true),
		clouds = child(Workspace.Terrain, "Clouds", "LookClouds", true),
	}
end

-- Stops a fade where it is.
function Apply.stop()
	if fading then
		fading:Disconnect()
		fading = nil
	end
end

-- Moves to `look` over `seconds` (0: at once). `layers` switches effects off (LookTuning.layers).
function Apply.fade(look: { [string]: any }, layers: { [string]: boolean }, seconds: number)
	Apply.stop()
	local targets = Apply.targets()
	for _, name in EFFECTS do
		targets[name].Enabled = layers[name] ~= false
	end

	-- Numbers and colours blend; anything else (the tonemapper) switches at once.
	local tracks = {}
	for _, section in SECTIONS do
		local instance = targets[section]
		for prop, value in look[section] or {} do
			local kind = typeof(value)
			if seconds > 0 and (kind == "number" or kind == "Color3") then
				table.insert(tracks, { instance = instance, prop = prop, from = instance[prop], to = value })
			else
				instance[prop] = value
			end
		end
	end
	if #tracks == 0 then
		return
	end

	local elapsed = 0
	local connection: RBXScriptConnection
	connection = RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		local t = math.clamp(elapsed / seconds, 0, 1)
		local a = t * t * (3 - 2 * t)
		for _, track in tracks do
			local from, to = track.from, track.to
			if track.prop == "ClockTime" then
				-- The short way round the clock, so the sun doesn't sweep the whole sky.
				local turn = (to - from + 12) % 24 - 12
				track.instance.ClockTime = (from + turn * a) % 24
			elseif typeof(to) == "number" then
				track.instance[track.prop] = from + (to - from) * a
			else
				track.instance[track.prop] = from:Lerp(to, a)
			end
		end
		if t >= 1 then
			connection:Disconnect()
			if fading == connection then
				fading = nil
			end
		end
	end)
	fading = connection
end

return Apply
