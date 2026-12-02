--[[
	BrandController.IronDeputyArt: what the Iron Deputy Legendary looks like
	(Tables.Brands IronDeputy). A tripod with two long revolvers under a gun
	shield with a deputy's star (Art.ironDeputy, LegendaryArtTable).

	On the clock the server shoots with (Movement.Brand.turretStage):
	  carried  through the charge it flies off the shoulder in a tumbling
	           arc, folded, to where it lands (Movement.Brand.turretAt)
	  unfold   it lands in a dust ring and a burst; the legs kick out about
	           their hinge
	  firing   a dashed ring marks its reach; the head swivels to each
	           target the server shot (Results "brandTurret"), the barrels
	           taking turns: a muzzle flash, a white tracer, a hit burst,
	           the gun kicking back; with nobody to shoot it sweeps slowly,
	           the badge glinting
	  fold     the legs fold back in, then it is gone in a puff

	IronDeputyArt.update(dt, now, folder, users) runs every frame;
	IronDeputyArt.onShot(result) takes the Results "brandTurret" message.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local LegendaryArtTable = require(ReplicatedStorage.Shared.Tables.LegendaryArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local IronDeputyArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)
local ART = LegendaryArtTable.ironDeputy

local LOOK = {
	iron = Color3.fromRGB(70, 74, 86),
	steel = Color3.fromRGB(214, 222, 236),
	gold = Color3.fromRGB(255, 200, 64),
	flashBody = Color3.fromRGB(255, 196, 72),
	flashCore = Color3.fromRGB(255, 255, 255),
	tracer = Color3.fromRGB(255, 250, 226),
	ring = Color3.fromRGB(255, 206, 90),
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	smoke = { Color3.fromRGB(196, 196, 204), Color3.fromRGB(120, 120, 132), Color3.fromRGB(236, 236, 240) },
	turnRate = 18, -- how fast the head swings to a target (per second, of the gap)
	kick = 0.22, -- studs the guns jump back on a shot
	kickSeconds = 0.07,
	idleAfter = 0.7, -- seconds with no shot before it starts sweeping
	glintEvery = 0.5,
}

type User = { character: Model, owner: Instance }
type Piece = { part: BasePart, spec: any, base: CFrame, axis: Vector3?, fold: number }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	ground: CFrame, -- where it stands, facing the aim
	reach: number,
	pieces: { Piece },
	ring: LegendFx.DashRing,
	yaw: number,
	aimYaw: number?,
	lastShot: number,
	shots: { { n: number, point: Vector3 } },
	landed: boolean,
	gone: boolean,
	glintAt: number,
}

local states: { [Model]: State } = {}

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local at, aim = Movement.Brand.origin(user.character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "IronDeputy"
	local spot = Movement.Brand.turretAt(brand, at, aim)
	spot = Vector3.new(spot.X, LegendFx.groundY(spot), spot.Z)
	local pieces = {}
	for _, spec in ART.pieces do
		local part = LegendFx.mesh("ironDeputy", spec.name)
		if part then
			if spec.kind == "guns" then
				part.Color = LOOK.steel
			elseif spec.kind == "badge" then
				part.Color = LOOK.gold
				part.Material = Enum.Material.Neon
			else
				part.Color = LOOK.iron
			end
			part.CFrame = HIDDEN
			part.Parent = holder
			local piece: Piece = { part = part, spec = spec, base = CFrame.new(spec.at), axis = nil, fold = 0 }
			if spec.kind == "leg" then
				-- folds about the hinge toward hanging straight down
				local d = (spec.at - ART.hinge).Unit
				local down = Vector3.new(0, -1, 0)
				local axis = d:Cross(down)
				if axis.Magnitude > 1e-3 then
					piece.axis = axis.Unit
					piece.fold = math.acos(math.clamp(d:Dot(down), -1, 1))
				end
			end
			table.insert(pieces, piece)
		end
	end
	holder.Parent = folder
	return {
		started = started,
		character = user.character,
		brand = brand,
		holder = holder,
		ground = CFrame.lookAt(spot, spot + aim),
		reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius,
		pieces = pieces,
		ring = LegendFx.dashRing(28, LOOK.ring, 0.4),
		yaw = 0,
		aimYaw = nil,
		lastShot = -math.huge,
		shots = {},
		landed = false,
		gone = false,
		glintAt = 0,
	}
end

local function headFrame(state: State, frame: CFrame, yaw: number): CFrame
	return frame * CFrame.new(ART.pivot) * CFrame.Angles(0, yaw, 0) * CFrame.new(-ART.pivot)
end

-- Places every piece: the whole tripod at `frame`, the legs folded `fold`
-- (0 open, 1 shut), the head turned `yaw`, the guns kicked back `kick`.
local function place(state: State, frame: CFrame, fold: number, yaw: number, kick: number)
	local head = headFrame(state, frame, yaw)
	local parts, cframes = {}, {}
	for _, piece in state.pieces do
		local kind = piece.spec.kind
		local cf
		if kind == "leg" then
			local turn = if piece.axis then CFrame.fromAxisAngle(piece.axis, piece.fold * fold) else CFrame.new()
			cf = frame * CFrame.new(ART.hinge) * turn * CFrame.new(piece.spec.at - ART.hinge)
		elseif kind == "hub" then
			cf = frame * piece.base
		elseif kind == "guns" then
			cf = head * piece.base * CFrame.new(0, 0, kick)
		else
			cf = head * piece.base
		end
		table.insert(parts, piece.part)
		table.insert(cframes, cf)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

local function hide(state: State)
	for _, piece in state.pieces do
		piece.part.CFrame = HIDDEN
	end
	state.ring:show(false)
end

local function step(state: State, dt: number, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local stage, u = Movement.Brand.turretStage(brand, elapsed)
	local frame = state.ground

	if stage == nil then
		if state.landed and not state.gone then
			state.gone = true
			LegendFx.puff(frame.Position + Vector3.new(0, 2, 0), 9, LOOK.smoke, 0.7)
			LegendFx.burst(frame.Position + Vector3.new(0, 2.5, 0), 5, LOOK.ring, LOOK.flashCore)
		end
		hide(state)
		return
	end

	if stage == "carried" then
		local draw = brand.drawSeconds or 0.3
		if elapsed < draw then
			hide(state)
			return
		end
		-- off the right shoulder in a tumbling arc, folded
		local root = state.character:FindFirstChild("HumanoidRootPart")
		local from = if root and root:IsA("BasePart")
			then root.CFrame * CFrame.new(0.8, 2.6, 0.6)
			else frame * CFrame.new(0, 4, 5)
		local e = math.clamp((elapsed - draw) / math.max(brand.riseSeconds - draw, 0.05), 0, 1)
		local position = from.Position:Lerp(frame.Position, e) + Vector3.new(0, 5 * e * (1 - e), 0)
		local tumble = CFrame.Angles((1 - e) * TAU, 0, 0)
		place(state, CFrame.lookAt(position, position + frame.LookVector) * tumble, 1, 0, 0)
		return
	end

	if not state.landed then
		state.landed = true
		LegendFx.ring(frame.Position + Vector3.new(0, 0.3, 0), 12, LOOK.ring, true, 0.5)
		LegendFx.burst(frame.Position + Vector3.new(0, 1, 0), 6, LOOK.flashBody, LOOK.flashCore)
		for i = 1, 6 do
			local a = i / 6 * TAU
			LegendFx.puff(frame.Position + Vector3.new(math.cos(a) * 2.2, 0.8, math.sin(a) * 2.2), 4, LOOK.dust, 0.6)
		end
	end

	local fold = 0
	if stage == "unfold" then
		fold = (1 - u) * (1 - u) -- kicks open fast
	elseif stage == "fold" then
		fold = u * u
	end

	-- shots the server sent: alternate barrels, flash, tracer, hit
	local head = headFrame(state, frame, state.yaw)
	for _, shot in state.shots do
		local muzzle = head * ART.muzzles[(shot.n % 2) + 1]
		LegendFx.burst(muzzle, 2.4, LOOK.flashBody, LOOK.flashCore)
		LegendFx.tracer(muzzle, shot.point, LOOK.tracer, 0.12, 0.06)
		LegendFx.burst(shot.point, 2.8, LOOK.flashBody, LOOK.flashCore)
		state.lastShot = now
		local localPoint = frame:PointToObjectSpace(shot.point) - ART.pivot
		state.aimYaw = math.atan2(-localPoint.X, -localPoint.Z)
	end
	table.clear(state.shots)

	-- the head: to the last target, or a slow sweep with nobody to shoot
	local goal = 0
	if stage == "firing" then
		if state.aimYaw and now - state.lastShot < LOOK.idleAfter then
			goal = state.aimYaw
		else
			goal = math.sin(elapsed * 1.4) * 0.7
		end
	end
	local gap = (goal - state.yaw + math.pi) % TAU - math.pi
	state.yaw += gap * math.min(1, LOOK.turnRate * dt)
	local since = now - state.lastShot
	local kick = if since < LOOK.kickSeconds then LOOK.kick * (1 - since / LOOK.kickSeconds) else 0
	place(state, frame, fold, state.yaw, kick)

	if stage == "firing" then
		state.ring:show(true)
		state.ring:place(frame.Position + Vector3.new(0, 0.2, 0), state.reach, elapsed * 0.5)
		if now >= state.glintAt then
			state.glintAt = now + LOOK.glintEvery
			for _, piece in state.pieces do
				if piece.spec.kind == "badge" then
					LegendFx.burst(piece.part.Position + head.LookVector * 0.2, 1.6, LOOK.gold, LOOK.flashCore)
				end
			end
		end
	else
		state.ring:show(false)
	end
end

local function finish(state: State)
	state.ring:destroy()
	state.holder:Destroy()
end

function IronDeputyArt.onShot(result: any)
	if typeof(result) ~= "table" or typeof(result.point) ~= "Vector3" then
		return
	end
	local shooter = if typeof(result.shooter) == "number" then Players:GetPlayerByUserId(result.shooter) else nil
	local character = shooter and shooter.Character
	if character == nil and typeof(result.model) == "Instance" and result.model:IsA("Model") then
		character = result.model
	end
	local state = character and states[character]
	if state then
		table.insert(state.shots, { n = if typeof(result.shot) == "number" then result.shot else 1, point = result.point })
	end
end

function IronDeputyArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "turret" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand) + 0.3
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
			step(state, dt, now)
		end
	end
	for character, state in states do
		if not seen[character] then
			finish(state)
			states[character] = nil
		end
	end
end

return IronDeputyArt
