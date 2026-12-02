--[[
	BrandController.FlashDrawArt: what the Flash Draw Legendary looks like
	(Tables.Brands FlashDraw). The quick-draw anime beat: one blink and the
	gunslinger is past them, gun already holstered; then they all drop.

	  Draw     a glint on the holster ("ting")
	  Charge   dust pushed out from the feet, a ring on the ground
	  Dash     (the first actSeconds of "fire", Movement.Brand.dashSpeed) a
	           white ring and a burst of dust where it left; afterimages of
	           the body every few frames, cyan and white, each cut after a
	           blink; wind lines streaking along the path; a thin white line
	           drawn from where it left to where the body is
	  Stand    the line hangs there, humming (flickering width)
	  Cut      cutAt after the dash: the line bursts end to end, the far
	           end first ("the slash catches up"), a hit burst every few
	           studs, a big ring at the start, and the line is gone

	FlashDrawArt.update(dt, now, folder, users) runs every frame.
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local FlashDrawArt = {}

local HIDDEN = CFrame.new(0, -10000, 0)

local LOOK = {
	ghostA = Color3.fromRGB(130, 236, 255),
	ghostB = Color3.fromRGB(255, 255, 255),
	ghostLife = 0.16, -- seconds an afterimage stays (then cut)
	ghostEvery = 0.025,
	line = Color3.fromRGB(255, 255, 255),
	lineWidth = 0.22,
	wind = Color3.fromRGB(214, 246, 255),
	gold = Color3.fromRGB(255, 214, 92),
	burstBody = Color3.fromRGB(130, 236, 255),
	burstCore = Color3.fromRGB(255, 255, 255),
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	cutEvery = 3, -- studs between the bursts along the line
	cutSweep = 0.12, -- seconds the bursts take to run the line's length
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	start: Vector3?,
	finish: Vector3?,
	line: BasePart,
	glinted: boolean,
	coiled: boolean,
	left: boolean,
	cut: boolean,
	ghostAt: number,
}

local states: { [Model]: State } = {}

local function rootOf(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local at, aim = Movement.Brand.origin(user.character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "FlashDraw"
	local line = LegendFx.part({
		Name = "SlashLine",
		Material = Enum.Material.Neon,
		Color = LOOK.line,
		Size = Vector3.new(LOOK.lineWidth, LOOK.lineWidth, 1),
		CFrame = HIDDEN,
		Parent = holder,
	})
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		at = at,
		aim = aim,
		start = nil,
		finish = nil,
		line = line,
		glinted = false,
		coiled = false,
		left = false,
		cut = false,
		ghostAt = 0,
	}
end

-- A blocky afterimage of the body where it is now, cut after a blink.
local function afterimage(character: Model, colour: Color3, parent: Instance)
	local model = Instance.new("Model")
	model.Name = "Afterimage"
	for _, part in character:GetChildren() do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Transparency < 1 then
			LegendFx.part({
				Name = part.Name,
				Material = Enum.Material.Neon,
				Color = colour,
				Transparency = 0.25,
				Size = part.Size * 0.96,
				CFrame = part.CFrame,
				Parent = model,
			})
		end
	end
	model.Parent = parent
	Debris:AddItem(model, LOOK.ghostLife)
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local character = state.character
	local root = rootOf(character)
	local draw = brand.drawSeconds or 0.25
	local leave = brand.riseSeconds
	local stop = leave + (brand.actSeconds or 0.2)
	local cutTime = stop + (brand.cutAt or 0.5)

	if not state.glinted and elapsed >= draw * 0.6 then
		state.glinted = true
		local hip = character:FindFirstChild("RightUpperLeg")
		if hip and hip:IsA("BasePart") then
			LegendFx.burst(hip.Position + state.aim * 0.4, 2.5, LOOK.gold, LOOK.burstCore)
		end
	end
	if not state.coiled and elapsed >= draw then
		state.coiled = true
		LegendFx.ring(state.at + Vector3.new(0, 0.3, 0), 10, LOOK.wind, true, 0.5)
		for i = 1, 6 do
			local a = i / 6 * 2 * math.pi
			LegendFx.puff(state.at + Vector3.new(math.cos(a) * 2, 0.8, math.sin(a) * 2), 3.5, LOOK.dust, 0.55)
		end
	end

	-- the dash
	if root and elapsed >= leave and elapsed < stop then
		if not state.left then
			state.left = true
			state.start = root.Position
			LegendFx.ring(root.Position, 14, LOOK.ghostB, false, 0.55)
			LegendFx.puff(root.Position - state.aim * 1.5 + Vector3.new(0, -1.5, 0), 9, LOOK.dust, 0.7)
		end
		if now >= state.ghostAt then
			state.ghostAt = now + LOOK.ghostEvery
			local flip = math.floor(elapsed / LOOK.ghostEvery) % 2 == 0
			afterimage(character, if flip then LOOK.ghostA else LOOK.ghostB, state.holder)
			-- a wind line streaking past
			local right = Vector3.new(-state.aim.Z, 0, state.aim.X)
			local off = right * (math.random() * 6 - 3) + Vector3.new(0, math.random() * 4 - 1.5, 0)
			LegendFx.tracer(root.Position + off - state.aim * 3, root.Position + off - state.aim * 12, LOOK.wind, 0.08, 0.1)
		end
		state.finish = root.Position
	end
	if root and state.left and elapsed >= stop and elapsed < stop + 0.05 then
		state.finish = root.Position -- where it really stopped
	end

	-- the line, from the dash until the cut
	local start, finish = state.start, state.finish
	if start and finish and not state.cut then
		local length = (finish - start).Magnitude
		if length > 0.5 then
			local hum = LOOK.lineWidth * (if elapsed >= stop then 0.8 + 0.4 * (math.floor(elapsed * 30) % 2) else 1)
			state.line.Size = Vector3.new(hum, hum, length)
			state.line.CFrame = CFrame.lookAt((start + finish) / 2, finish)
		end
	end

	-- the cut
	if not state.cut and elapsed >= cutTime and start and finish then
		state.cut = true
		state.line.CFrame = HIDDEN
		local run = finish - start
		local length = run.Magnitude
		local n = math.max(1, math.floor(length / LOOK.cutEvery))
		for i = n, 0, -1 do
			local spot = start + run * (i / n)
			local delay = LOOK.cutSweep * (n - i) / n
			task.delay(delay, function()
				LegendFx.burst(spot, 6, LOOK.burstBody, LOOK.burstCore, 0.55)
			end)
		end
		LegendFx.ring(start, 22, LOOK.ghostB, false, 0.6)
		LegendFx.ring(Vector3.new(start.X, state.at.Y + 0.3, start.Z), 26, LOOK.ghostA, true, 0.6)
	end
end

local function finish(state: State)
	state.holder:Destroy()
end

function FlashDrawArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "dash" and started ~= nil then
			local elapsed = now - started
			local cutTime = brand.riseSeconds + (brand.actSeconds or 0.2) + (brand.cutAt or 0.5)
			live = elapsed >= 0 and elapsed < cutTime + 0.4
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if live and state == nil then
			state = build(user, brand, started :: number, folder)
			states[character] = state
		end
		if state then
			seen[character] = true
			step(state, now)
		end
	end
	for character, state in states do
		if not seen[character] then
			finish(state)
			states[character] = nil
		end
	end
end

return FlashDrawArt
