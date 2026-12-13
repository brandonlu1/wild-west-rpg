--!strict
--[[
	ToolController (client): tools in the hands (design p5; T43). The server
	decides (Services/World/Tools) and writes the character's Tool and
	ToolAt; Shared.Tools.Rules and Tables.Tools say what that looks like.

	  Hotbar  one slot, order 7 after DASH, for the tool worn in the
	          Inventory's Tool slot, or the one in the hands if another (the
	          pick a vein took out of the bag): its name (with how many, for a
	          stack), lit while a tool is in the hands, hidden while there is
	          neither. Its
	          input is Tool (T, d-pad down, or a tap on the slot through the
	          input's Touch binding; a d-pad press goes to a prompt on that
	          button instead while one shows, as the horses' Ride does); a
	          press asks the server (ToolRequest) to
	          take the worn tool out, put away what is held, or drink the
	          worn tonic (Rules.press). The slot keeps the hotbar's look; the
	          tool wheel that will pick among all tools comes later.
	  Props   every character's tool, from its attributes (Props): a held
	          tool at its hold spot, a drink's bottle along its clip. Only
	          characters with a tool in the hands are drawn each frame.
	  Clips   this player's own: the held tool's loop (the lantern swept
	          through the dark, the spyglass at the eye) or the drink, on the
	          Animator; animations replicate to everyone else.
	  Light   a warm light in each lantern held, on for the nearest few only
	          (LIGHTS, by the device's quality tier). Roblox lights pass
	          through walls, so the range stays short.
	  Lens    the spyglass narrows this player's view while held: lensZoom()
	          is taken off the field of view by AimController, which owns it.

	  ToolController.lensZoom()  degrees the spyglass takes off the view now
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Movement.Config)
local Inputs = require(ReplicatedStorage.Shared.Movement.Inputs)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local Quality = require(ReplicatedStorage.Shared.Util.Quality)
local Rules = require(ReplicatedStorage.Shared.Tools.Rules)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)
local Props = require(script.Props)

local ToolController = {}

ToolController.Needs = {}

local INPUT = "Tool" -- Config.Input.actions
local INPUT_WAIT = 30 -- seconds to wait for the server-built input
local SLOT_ORDER = 7 -- after DASH (6)
local LENS_SECONDS = 0.3 -- the spyglass's ease to the eye and back
local CLIP_FADE = 0.15
local LIGHTS = { high = 4, medium = 2, low = 1 } -- lanterns lit at once: the nearest to the camera
local PAD_BUTTON: Enum.KeyCode = (Config.Input.actions :: any)[INPUT].gamepad
local GAMEPADS: { [Enum.UserInputType]: boolean } = {}
for i = 1, 8 do
	GAMEPADS[(Enum.UserInputType :: any)["Gamepad" .. i]] = true
end

local CLIPS: { [string]: any } = (TestKit :: any).clips

local localPlayer = Players.LocalPlayer
local controllers: any
local slot: any = nil
local worn: { key: string, count: number }? = nil -- the record in the Inventory's Tool slot
local shown: string? = nil -- the slot's last label
local litShown: boolean? = nil
local holders: { [Model]: boolean } = {} -- characters with a tool in the hands: the only ones drawn each frame
local watching: { [Model]: RBXScriptConnection } = {}
local lampFor: { [Model]: PointLight } = {} -- by character
local lamps: { PointLight } = {} -- this frame's, reused
local lampDistance: { [PointLight]: number } = {}
local padPrompts: { [ProximityPrompt]: boolean } = {} -- shown prompts on PAD_BUTTON
local lensBlend = 0
local lensDepth = 0 -- degrees the last lens held takes off the view
local track: AnimationTrack? = nil -- this player's hold loop or drink
local trackFor: { key: string?, at: number? } = {}

local function heldBy(character: Model): (string?, number)
	local key = character:GetAttribute(Rules.TOOL)
	local at = character:GetAttribute(Rules.TOOL_AT)
	return (if type(key) == "string" then key else nil), (if type(at) == "number" then at else 0)
end

-- As drawn: a gun out hides the tool at once, before the server puts it away.
local function shownIn(character: Model): (string?, number)
	local key, at = heldBy(character)
	return (if Rules.handsFree(character) then key else nil), at
end

local function smoothstep(x: number): number
	return x * x * (3 - 2 * x)
end

-- Hotbar ------------------------------------------------------------------------

local function onInventory(snapshot: any)
	local id = snapshot.equipped[Rules.SLOT]
	local record = id and snapshot.items[id]
	worn = if record then { key = record.key, count = record.count } else nil
end

-- The held tool (not a drink) or else the worn one; the label only changes when it must.
local function showSlot(held: string?)
	local key = if held and not Rules.usedFromSlot(held) then held else worn and worn.key
	local name = key and (Items[key] and Items[key].name or key)
	local label = if name and worn and worn.key == key and worn.count > 1 then `{name} x{worn.count}` else name
	if label ~= shown then
		shown = label
		slot.setVisible(label ~= nil)
		if name and label then
			slot.setName(label)
			slot.setIcon(name) -- no tool icons yet: Ui.Icons draws the initials (ART)
		end
	end
	local lit = held ~= nil
	if lit ~= litShown then
		litShown = lit
		slot.setLit(lit)
	end
end

-- Mounting a horse on d-pad down must not also drink a tonic: the press is the prompt's.
local function padPressForPrompt(): boolean
	if not GAMEPADS[UserInputService:GetLastInputType()] then
		return false
	end
	for prompt in padPrompts do
		if prompt.Parent ~= nil and prompt.Enabled then
			return true
		end
		padPrompts[prompt] = nil
	end
	return false
end

local function press()
	local character = localPlayer.Character
	if character == nil or padPressForPrompt() then
		return
	end
	local op = Rules.press(worn and worn.key, (heldBy(character)))
	if op then
		Net.send("ToolRequest", op)
	end
end

local function listen()
	local action = Inputs.waitFor(localPlayer, INPUT, INPUT_WAIT)
	if action == nil then
		warn(`[ToolController] no {INPUT} input after {INPUT_WAIT} s; the tool key does nothing`)
		return
	end
	action.Pressed:Connect(press)
end

-- This player's clips -----------------------------------------------------------------

local function stopClip()
	if track then
		track:Stop(CLIP_FADE)
		track:Destroy()
		track = nil
	end
end

-- The held tool's loop, or the drink once, as the attributes change.
local function playClip(character: Model, key: string?, at: number)
	if trackFor.key == key and trackFor.at == at then
		return
	end
	trackFor = { key = key, at = at }
	stopClip()
	local def = Rules.def(key)
	local clipName = def and (def.useClip or def.holdClip)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if clipName == nil or animator == nil then
		return
	end
	local clip = CLIPS[clipName]
	local animation = Instance.new("Animation")
	animation.AnimationId = "rbxassetid://" .. Config.Library[clip.key].id
	local loaded = animator:LoadAnimation(animation)
	loaded.Looped = clip.loop
	loaded.Priority = Enum.AnimationPriority.Action
	loaded:Play(CLIP_FADE)
	if not clip.loop then
		loaded.TimePosition = math.clamp(Workspace:GetServerTimeNow() - at, 0, clip.length) -- in step with the props' timeline
	end
	track = loaded
end

-- Lantern light -----------------------------------------------------------------------

-- The light at the lantern's glass (its shape's tip), made when the lantern comes out.
local function lampOf(character: Model, model: Model, prop: string, spec: ToolTable.Light): PointLight
	local existing = lampFor[character]
	if existing then
		return existing
	end
	local holder = model:FindFirstChildWhichIsA("BasePart") :: BasePart
	local tip = (TestKit :: any).props[prop].tip
	local attachment = Instance.new("Attachment")
	attachment.Name = "LightSpot"
	attachment.CFrame = holder.CFrame:ToObjectSpace(model:GetPivot() * CFrame.new(tip[1], tip[2], tip[3]))
	attachment.Parent = holder
	local light = Instance.new("PointLight")
	light.Range = spec.range
	light.Brightness = spec.brightness
	light.Color = spec.colour
	light.Shadows = false
	light.Parent = attachment
	lampFor[character] = light
	return light
end

local function nearerLamp(a: PointLight, b: PointLight): boolean
	return lampDistance[a] < lampDistance[b]
end

local function lightLanterns()
	table.sort(lamps, nearerLamp)
	local most = Quality.at(LIGHTS)
	for i, light in lamps do
		local on = i <= most
		if light.Enabled ~= on then
			light.Enabled = on
		end
	end
end

-- Characters ------------------------------------------------------------------------------

local function dropProps(character: Model)
	Props.drop(character)
	lampFor[character] = nil
end

local function forgetCharacter(character: Model)
	holders[character] = nil
	local connection = watching[character]
	if connection then
		connection:Disconnect()
		watching[character] = nil
	end
	dropProps(character)
end

local function watchCharacter(character: Model)
	local function changed()
		if character:GetAttribute(Rules.TOOL) ~= nil then
			holders[character] = true
		elseif holders[character] then
			holders[character] = nil
			dropProps(character)
		end
	end
	if watching[character] == nil then
		watching[character] = character:GetAttributeChangedSignal(Rules.TOOL):Connect(changed)
	end
	changed()
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(watchCharacter)
	player.CharacterRemoving:Connect(forgetCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

-- Every frame ----------------------------------------------------------------------------

local function update(dt: number)
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	local now = Workspace:GetServerTimeNow()
	table.clear(lamps)
	table.clear(lampDistance)
	for character in holders do
		local key, at = shownIn(character)
		Props.show(character, Rules.props(key, now - at))
		local def = Rules.def(key)
		if def and def.use == "light" and def.prop and def.light then
			local model = Props.model(character, def.prop)
			if model then
				local light = lampOf(character, model, def.prop, def.light)
				table.insert(lamps, light)
				lampDistance[light] = (model:GetPivot().Position - eye).Magnitude
			end
		end
	end
	lightLanterns()

	local character = localPlayer.Character
	local key: string? = nil
	if character then
		local at
		key, at = shownIn(character)
		playClip(character, key, at)
	end
	if slot then
		showSlot(key)
	end
	local lens = Rules.def(key)
	local looking = lens ~= nil and lens.use == "lens" and lens.lensFov ~= nil
	if looking then
		lensDepth = Config.BaseFov - (lens :: any).lensFov
	end
	local step = dt / LENS_SECONDS
	lensBlend = if looking then math.min(1, lensBlend + step) else math.max(0, lensBlend - step)
end

function ToolController.lensZoom(): number
	return lensDepth * smoothstep(lensBlend)
end

function ToolController.init(registry)
	controllers = registry
end

function ToolController.start()
	slot = controllers.Hud.slot("Tool", { name = "Tool", key = "T", order = SLOT_ORDER, action = INPUT })
	slot.setVisible(false)
	controllers.InventoryController.onChanged(onInventory)
	task.spawn(listen)
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		if prompt.GamepadKeyCode == PAD_BUTTON then
			padPrompts[prompt] = true
		end
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
		padPrompts[prompt] = nil
	end)
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		if player.Character then
			forgetCharacter(player.Character)
		end
	end)
	RunService.RenderStepped:Connect(update)
	localPlayer.CharacterRemoving:Connect(function()
		stopClip()
		trackFor = {}
	end)
end

return ToolController
