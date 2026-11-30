--!strict
--[[
	Feel.DamageNumbers: the numbers over what you hit (design doc section 11).

	  Who sees them   the attacker, for their own damage. Damage you take is
	                  told by your health bar instead.
	  Pop             appears at the hit point at 1.4 times its size, shrinks to
	                  size over 6 frames, drifts up 1.5 studs over 0.8 s, fades
	                  over the last 0.3 s. A heavier hit's number is bigger.
	  Rolling total   hits on the same target within 0.3 s add into the number
	                  already there, which pops again each time. A burst shows
	                  as one climbing total, not a pile of numbers.
	  Placement       a random half stud to one side so stacked numbers don't
	                  overlap. At most 8 on screen; the oldest fade early.
	  Types           white normally; a headshot or crit is gold, larger, with a
	                  small star burst behind it (a shape, not only a colour).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local DamageNumbers = {}

type Entry = {
	gui: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	scale: UIScale,
	star: Frame?,
	holder: Attachment,
	target: Model?,
	total: number,
	age: number,
	popLeft: number,
	popFrom: number,
	size: number,
	lastHit: number,
	crit: boolean,
}

local entries: { Entry } = {}
local playerGui: Instance? = nil

local function commas(n: number): string
	local digits = string.format("%d", math.floor(n + 0.5))
	local out = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return if out:sub(1, 1) == "," then out:sub(2) else out
end

-- A four-pointed burst behind a crit: two thin bars crossed, and two more at 45 degrees.
local function starBehind(parent: Instance, color: Color3): Frame
	local star = Instance.new("Frame")
	star.Name = "Star"
	star.BackgroundTransparency = 1
	star.AnchorPoint = Vector2.new(0.5, 0.5)
	star.Position = UDim2.fromScale(0.5, 0.5)
	star.Size = UDim2.fromOffset(10, 10)
	star.ZIndex = 1
	star.Parent = parent
	for i = 0, 3 do
		local ray = Instance.new("Frame")
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.fromOffset(if i % 2 == 0 then 48 else 30, 3) -- small: it sits behind the digits
		ray.Rotation = i * 45
		ray.BackgroundColor3 = color
		ray.BackgroundTransparency = 0.5
		ray.BorderSizePixel = 0
		ray.ZIndex = 1
		ray.Parent = star
	end
	return star
end

local function setCrit(entry: Entry)
	local N = Tuning.numbers
	if entry.crit then
		return
	end
	entry.crit = true
	entry.label.TextColor3 = N.colors.crit
	entry.star = starBehind(entry.label.Parent :: Instance, N.colors.crit)
end

-- `weightSize`: the hit weight's number size. `crit`: a headshot or crit.
function DamageNumbers.show(target: Model?, point: Vector3, damage: number, weightSize: number, crit: boolean)
	if not Settings.numbers() or playerGui == nil then
		return
	end
	local N = Tuning.numbers
	local now = os.clock()

	-- Add into the number already over this target, if it is fresh.
	if target then
		for _, entry in entries do
			if entry.target == target and now - entry.lastHit < N.mergeWindow and entry.age < N.life - N.fadeLast then
				entry.total += damage
				entry.lastHit = now
				entry.age = 0
				entry.label.Text = commas(entry.total)
				entry.size = math.max(entry.size, weightSize * (if crit then Tuning.modifiers.headshot.number else 1))
				entry.popFrom = N.rollPop
				entry.popLeft = Settings.frames(N.popFrames)
				if crit then
					setCrit(entry)
				end
				return
			end
		end
	end

	-- The oldest make way.
	if #entries >= N.maxOnScreen then
		entries[1].age = math.max(entries[1].age, N.life - N.fadeLast)
	end

	local holder = Instance.new("Attachment")
	holder.WorldPosition = point
	holder.Parent = Workspace.Terrain

	local gui = Instance.new("BillboardGui")
	gui.Name = "DamageNumber"
	gui.Adornee = holder
	gui.Size = UDim2.fromOffset(260, 90)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 300
	gui.ResetOnSpawn = false
	gui.StudsOffsetWorldSpace = Vector3.new((math.random() * 2 - 1) * N.sideways, 0.3, 0)

	local root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.Text = commas(damage)
	label.TextSize = N.size
	label.TextColor3 = N.colors.normal
	label.ZIndex = 2
	label.Parent = root
	local stroke = Instance.new("UIStroke")
	stroke.Color = N.outline
	stroke.Thickness = 2
	stroke.Parent = label
	gui.Parent = playerGui

	local entry: Entry = {
		gui = gui,
		label = label,
		stroke = stroke,
		scale = scale,
		star = nil,
		holder = holder,
		target = target,
		total = damage,
		age = 0,
		popLeft = Settings.frames(N.popFrames),
		popFrom = N.popScale,
		size = weightSize * (if crit then Tuning.modifiers.headshot.number else 1),
		lastHit = now,
		crit = false,
	}
	if crit then
		setCrit(entry)
	end
	table.insert(entries, entry)
end

function DamageNumbers.update(dt: number)
	local N = Tuning.numbers
	local popSeconds = Settings.frames(N.popFrames)
	for i = #entries, 1, -1 do
		local e = entries[i]
		e.age += dt
		if e.age >= N.life then
			e.gui:Destroy()
			e.holder:Destroy()
			table.remove(entries, i)
			continue
		end
		-- Size: starts big, shrinks to size (and again each time a rolling total grows).
		e.popLeft = math.max(e.popLeft - dt, 0)
		local pop = 1 + (e.popFrom - 1) * (e.popLeft / popSeconds)
		e.scale.Scale = e.size * pop
		-- Drifts up, slowing.
		local travel = 1 - (1 - e.age / N.life) ^ 2
		local offset = e.gui.StudsOffsetWorldSpace
		e.gui.StudsOffsetWorldSpace = Vector3.new(offset.X, 0.3 + N.rise * travel, 0)
		-- Fades over the last stretch.
		local fade = math.clamp((e.age - (N.life - N.fadeLast)) / N.fadeLast, 0, 1)
		e.label.TextTransparency = fade
		e.stroke.Transparency = fade
		if e.star then
			for _, ray in e.star:GetChildren() do
				(ray :: Frame).BackgroundTransparency = 0.5 + 0.5 * fade
			end
		end
	end
end

function DamageNumbers.start()
	playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
end

return DamageNumbers
