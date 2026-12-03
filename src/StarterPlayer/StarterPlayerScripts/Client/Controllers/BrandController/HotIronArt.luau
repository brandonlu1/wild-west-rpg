--[[
	BrandController.HotIronArt: what the Hot Iron Legendary looks like
	(Tables.Brands HotIron). Drawn in StyleKit.Forge: white-hot iron cooling
	in hard steps to char, steam boiling off it.

	On the clock the server works with (Movement.Brand.ironSlamAt,
	ironBurnAt), on the spot the shooter aimed at (Movement.Brand.target):
	  The shot    (the start of the fire phase) a tracer into the sky; high
	              over the spot a white glint, and the giant branding iron
	              drops out of it red-hot, speed lines along its fall; its
	              shadow swells on the ground inside a marching orange ring.
	              For anyone near: a warm, hard grade
	  The slam    one white frame for anyone near (a tint with flash
	              reduction), a flat shock ring, a dust ring, cracks out of
	              the ground; the iron holds a beat, shuddering, then is
	              yanked back into the sky
	  The brand   a Rocking M burned into the dirt, white-hot, stepping down
	              through yellow, orange and cherry to char on the burns: each
	              burn a flat ring at its reach and a spit of embers; steam
	              boils off it the whole time it glows, soot once it is char

	HotIronArt.update(dt, now, folder, users) runs every frame.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)
local StyleKit = require(script.Parent.StyleKit)

local HotIronArt = {}

local Forge = StyleKit.Forge
local Manga = StyleKit.Manga

local LOOK = {
	fall = 85, -- studs up the iron drops from
	shaft = 30,
	glyphReach = 5, -- studs from the glyph's middle to its corners at size 1
	hold = 0.3, -- seconds it stays in the dirt after the slam
	yank = 0.45, -- seconds it takes to go back up
	steamEvery = 0.1,
	sootEvery = 0.25,
	after = 0.4,
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	target: Vector3?,
	frame: CFrame?,
	radius: number,
	burnRadius: number,
	size: number,
	shot: boolean,
	slammed: boolean,
	burned: number,
	heatStep: number,
	puffAt: number,
	iron: any?,
	shadow: BasePart?,
	ring: any?,
	brandMark: any?,
	cracks: any?,
	grade: any?,
}

local states: { [Model]: State } = {}

local function alive(model: Model): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return humanoid == nil or humanoid.Health > 0
end

local function handOf(character: Model): Vector3?
	local hand = character:FindFirstChild("RightHand")
	return if hand and hand:IsA("BasePart") then hand.Position else nil
end

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function dropShadow(state: State)
	if state.shadow then
		state.shadow:Destroy()
		state.shadow = nil
	end
	if state.ring then
		state.ring:destroy()
		state.ring = nil
	end
end

local function slam(state: State)
	local target = state.target :: Vector3
	local up = Vector3.yAxis
	dropShadow(state)
	if state.grade then
		StyleKit.flash(Forge.HEAT[1], 2)
	end
	if state.iron then
		state.iron.heat(Forge.HEAT[1])
	end
	LegendFx.ring(target + up * 0.2, state.radius * 2.4, Forge.HEAT[2], true, 0.45)
	LegendFx.ring(target + up * 3, state.radius * 2, Forge.HEAT[1], false, 0.3)
	LegendFx.burst(target + up * 2, 9, Forge.HEAT[3], Forge.HEAT[1], 0.4)
	for i = 1, 8 do
		local a = i / 8 * 2 * math.pi
		LegendFx.puff(target + Vector3.new(math.cos(a), 0, math.sin(a)) * state.radius * 0.9 + up, 5, Forge.DUST, 0.7)
	end
	state.cracks = Forge.cracks(target, state.radius * 1.1)
	state.brandMark = Forge.brand(state.frame :: CFrame, state.size)
	Forge.embers(target + up, 18, 0.9)
end

local function step(state: State, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	if state.target == nil then
		local target = Movement.Brand.target(state.character)
		if target == nil then
			return
		end
		state.target = target
		local aim = Movement.Brand.aim(state.character)
		state.frame = CFrame.lookAt(target, target + aim)
	end
	local target = state.target :: Vector3
	local frame = state.frame :: CFrame
	local up = Vector3.yAxis
	local riseAt = brand.riseSeconds
	local slamAt = Movement.Brand.ironSlamAt(brand)

	if not state.shot and elapsed >= riseAt then
		state.shot = true
		local hand = handOf(state.character) or target
		LegendFx.tracer(hand, hand + Vector3.new(0, 45, 0), Forge.HEAT[1], 0.2, 0.08)
		local high = target + up * LOOK.fall
		LegendFx.burst(high, 6, Forge.HEAT[2], Forge.HEAT[1], 0.35)
		Manga.speedLines(high, target, 10, state.size * 3, slamAt - riseAt)
		state.iron = Forge.iron(state.size, LOOK.shaft)
		state.shadow = LegendFx.part({
			Name = "IronShadow",
			Shape = Enum.PartType.Cylinder,
			Color = Forge.CHAR,
			Transparency = 0.35,
			Size = Vector3.new(0.06, 1, 1),
			CFrame = CFrame.new(target + up * 0.05) * CFrame.Angles(0, 0, math.pi / 2),
			Parent = workspace:FindFirstChild("Effects") or workspace,
		})
		state.ring = LegendFx.dashRing(28, Forge.HEAT[3], 0.4)
		state.ring:show(true)
		local root = rootOf(state.character)
		if StyleKit.near(target, 110) or (root and StyleKit.near(root.Position)) then
			state.grade = StyleKit.grade(Forge.GRADE)
		end
	end
	if not state.shot then
		return
	end

	-- the iron: falling, in the dirt, yanked away
	if state.iron then
		local afterSlam = elapsed - slamAt
		if afterSlam < 0 then
			local u = math.clamp((elapsed - riseAt) / (slamAt - riseAt), 0, 1)
			local height = LOOK.fall * (1 - u * u)
			local tilt = (1 - u) * 0.22
			state.iron.place(frame * CFrame.new(0, height, 0) * CFrame.Angles(tilt, 0, tilt * 0.5))
			if state.shadow then
				local r = state.radius * (0.15 + 0.85 * u)
				state.shadow.Size = Vector3.new(0.06, r * 2, r * 2)
			end
			if state.ring then
				state.ring:place(target + up * 0.15, state.radius, elapsed * 0.8)
			end
		elseif afterSlam < LOOK.hold then
			local shake = (LOOK.hold - afterSlam) / LOOK.hold * 0.25
			state.iron.place(frame * CFrame.new((math.random() - 0.5) * shake, 0, (math.random() - 0.5) * shake))
			if afterSlam > 3 / 60 then
				state.iron.heat(Forge.HEAT[4])
			end
		elseif afterSlam < LOOK.hold + LOOK.yank then
			local u = (afterSlam - LOOK.hold) / LOOK.yank
			state.iron.place(frame * CFrame.new(0, u * u * 100, 0))
		else
			state.iron.destroy()
			state.iron = nil
		end
	end

	if not state.slammed and elapsed >= slamAt then
		state.slammed = true
		slam(state)
	end
	if not state.slammed then
		return
	end

	-- the brand cooling, the burns
	local ticks = brand.burnTicks or 6
	local burnEnd = Movement.Brand.ironBurnAt(brand, ticks)
	local cool = (elapsed - slamAt) / (burnEnd - slamAt + 0.3)
	local colour, glowing = Forge.heat(cool)
	local heatStep = if glowing then math.floor(math.clamp(cool, 0, 1) * (#Forge.HEAT + 1)) else #Forge.HEAT + 1
	if heatStep ~= state.heatStep and state.brandMark then
		state.heatStep = heatStep
		state.brandMark.heat(colour, glowing)
		if not glowing then
			LegendFx.puff(target + up * 1.5, 8, Forge.SOOT, 0.8)
			if state.grade then
				state.grade.stop()
				state.grade = nil
			end
		end
	end
	while state.burned < ticks and elapsed >= Movement.Brand.ironBurnAt(brand, state.burned + 1) do
		state.burned += 1
		if glowing then
			LegendFx.ring(target + up * 0.25, state.burnRadius * 2, colour, true, 0.35)
		end
		if state.brandMark then
			Forge.embers(state.brandMark.somewhere() + up * 0.5, 6, 0.7)
		end
	end
	if state.brandMark and now >= state.puffAt then
		state.puffAt = now + (if glowing then LOOK.steamEvery else LOOK.sootEvery)
		local at = state.brandMark.somewhere() + up * (1 + math.random() * 2)
		LegendFx.puff(at, 3 + math.random() * 2, if glowing then Forge.STEAM else Forge.SOOT, 0.7)
	end
end

local function finish(state: State)
	dropShadow(state)
	if state.grade then
		state.grade.stop()
	end
	if state.iron then
		state.iron.destroy()
	end
	if state.brandMark then
		state.brandMark.destroy()
	end
	if state.cracks then
		state.cracks.destroy()
	end
end

function HotIronArt.update(_dt: number, now: number, _folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "iron" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand) + LOOK.after
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if live and state == nil and alive(character) then
			local scaled = Brands.scaled(brand, user.owner:GetAttribute("Power"))
			local burnRadius = (brand.burnRadius or brand.radius) * scaled.radius / brand.radius
			state = {
				started = started :: number,
				character = character,
				brand = brand,
				target = nil,
				frame = nil,
				radius = scaled.radius,
				burnRadius = burnRadius,
				size = burnRadius / LOOK.glyphReach,
				shot = false,
				slammed = false,
				burned = 0,
				heatStep = -1,
				puffAt = 0,
			}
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

return HotIronArt
