--!strict
--[[
	ToolController (client): tools in the hands (design p5; T43). The server
	decides (Services/World/Tools) and writes the character's Tool and
	ToolAt; Shared.Tools.Rules and Tables.Tools say what that looks like.

	  Hotbar  one slot, order 7 after DASH, for the tool worn in the
	          Inventory's Tool slot, or the one in the hands if another (the
	          pick a vein took out of the bag): its icon and name (with how
	          many, for a stack), lit while a tool is in the hands, hidden
	          while there is neither. Its input is Tool (T, d-pad down, or a
	          tap on the slot through the input's Touch binding; a d-pad press
	          goes to a prompt on that button instead while one shows, as the
	          horses' Ride does). A tap asks the server (ToolRequest) to take
	          the worn tool out, put away what is held, or drink the worn
	          tonic (Rules.press).
	  Wheel   holding the input opens the tool wheel (Hud.toolWheel) with
	          every tool in Tables.Tools' wheel order, those in the bag
	          lit; letting go takes the pointed one out: worn first if it
	          isn't (InventoryController equip), then what is in the hands
	          put away and it held, or used from the slot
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
	          is taken off the field of view by AimController, which owns it,
	          and the HUD shows the glass's view (Hud.setLens); the phone's
	          CLOSE there puts it away.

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
local PropSpot = require(ReplicatedStorage.Shared.Util.PropSpot)
local Quality = require(ReplicatedStorage.Shared.Util.Quality)
local Rules = require(ReplicatedStorage.Shared.Tools.Rules)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)
local Props = require(script.Props)

local ToolController = {}

ToolController.Needs = {}

local INPUT = "Tool" -- Config.Input.actions
local INPUT_WAIT = 30 -- seconds to wait for the server-built input
local SLOT_ORDER = 7 -- after the loadout's four (1 to 4), on the hotbar's items side
local HOLD_SECONDS = 0.25 -- the input held this long opens the wheel; shorter is a tap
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
-- Tools in the bag by key: one record to wear and how many in all.
local owned: { [string]: { id: string, count: number } } = {}
local wheelTools: { string } = {} -- Tables.Tools' wheel, clockwise from the top
local heldSince: number? = nil -- the tool input went down
local wheel: any = nil
local lensShown = -1
local slotStale = true -- the worn record changed since the slot was drawn
local slotHeld: string? = nil -- what the hands held when it was drawn
local holders: { [Model]: boolean } = {} -- characters with a tool in the hands: the only ones drawn each frame
local watching: { [Model]: RBXScriptConnection } = {}
local lampFor: { [Model]: PointLight } = {} -- by character, while its lantern's model lives
local lamps: { PointLight } = {} -- this frame's, reused
local lampDistance: { [PointLight]: number } = {}
local padPrompts: { [ProximityPrompt]: boolean } = {} -- shown prompts on PAD_BUTTON
local lensBlend = 0
local lensDepth = 0 -- degrees the last lens held takes off the view
local tracks: { [string]: AnimationTrack } = {} -- this character's loaded clips, by name
local track: AnimationTrack? = nil -- the one playing: the hold loop or the drink
local trackFor: { key: string?, at: number? } = {}

-- As drawn: a gun out hides the tool at once, before the server puts it away.
local function shownIn(character: Model): (string?, number)
	local key, at = Rules.held(character)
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
	table.clear(owned)
	for itemId, item in snapshot.items do
		local def = ToolTable[item.key]
		if def and def.wheel then
			local have = owned[item.key]
			if have then
				have.count += item.count
			else
				owned[item.key] = { id = itemId, count = item.count }
			end
		end
	end
	slotStale = true
end

-- The held tool (not a drink) or else the worn one.
local function showSlot(held: string?)
	local key = if held and not Rules.usedFromSlot(held) then held else worn and worn.key
	local name = key and (Items[key] and Items[key].name or key)
	slot.setVisible(name ~= nil)
	if name then
		local def = Rules.def(key)
		slot.setName(if worn and worn.key == key and worn.count > 1 then `{name} x{worn.count}` else name)
		slot.setIcon(def and def.icon)
	end
	slot.setLit(held ~= nil)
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
	local op = Rules.press(worn and worn.key, (Rules.held(character)))
	if op then
		Net.send("ToolRequest", op)
	end
end

-- The wheel ------------------------------------------------------------------------------

local function openWheel()
	local entries = {}
	local pointed = 1
	for i, key in wheelTools do
		local def = ToolTable[key]
		local have = owned[key]
		table.insert(entries, {
			key = key,
			name = Items[key].name,
			icon = def.icon,
			blurb = def.blurb,
			count = if have then have.count else 0,
			owned = have ~= nil,
		})
		if worn and worn.key == key then
			pointed = i
		end
	end
	wheel.open(entries, pointed)
end

-- The tool picked on the wheel into the hands (or used, from the slot).
local function choose(key: string?)
	local character = localPlayer.Character
	if key == nil or character == nil then
		return
	end
	local held = Rules.held(character)
	if held == key or (held ~= nil and Rules.usedFromSlot(held)) then
		return -- out already, or a use under way
	end
	local function bringOut()
		if held ~= nil then
			Net.send("ToolRequest", "stow")
		end
		local op = Rules.press(key, nil)
		if op then
			Net.send("ToolRequest", op)
		end
	end
	if worn and worn.key == key then
		bringOut()
		return
	end
	local have = owned[key]
	if have == nil then
		return
	end
	controllers.InventoryController.request("equip", { id = have.id }, function(ok: boolean, err: string?)
		if ok then
			bringOut()
		else
			warn(`[ToolController] couldn't wear {key}: {err}`)
		end
	end)
end

local function listen()
	local action = Inputs.waitFor(localPlayer, INPUT, INPUT_WAIT)
	if action == nil then
		warn(`[ToolController] no {INPUT} input after {INPUT_WAIT} s; the tool key does nothing`)
		return
	end
	-- A tap is a press; a hold opens the wheel (update), and letting go picks.
	action.Pressed:Connect(function()
		heldSince = if padPressForPrompt() then nil else os.clock()
	end)
	action.Released:Connect(function()
		local since = heldSince
		heldSince = nil
		if wheel.isOpen() then
			choose(wheel.close())
		elseif since then
			press()
		end
	end)
end

-- This player's clips -----------------------------------------------------------------

local function stopClip()
	if track then
		track:Stop(CLIP_FADE)
		track = nil
	end
end

local function forgetClips()
	stopClip()
	for _, loaded in tracks do
		loaded:Destroy()
	end
	table.clear(tracks)
	trackFor = {}
end

local function trackOf(animator: Animator, clipName: string): AnimationTrack
	local loaded = tracks[clipName]
	if loaded == nil then
		local clip = CLIPS[clipName]
		local animation = Instance.new("Animation")
		animation.AnimationId = "rbxassetid://" .. Config.Library[clip.key].id
		loaded = animator:LoadAnimation(animation)
		loaded.Looped = clip.loop
		loaded.Priority = Enum.AnimationPriority.Action
		tracks[clipName] = loaded
	end
	return loaded :: AnimationTrack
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
	local loaded = trackOf(animator, clipName)
	loaded:Play(CLIP_FADE)
	local clip = CLIPS[clipName]
	if not clip.loop then
		loaded.TimePosition = math.clamp(Workspace:GetServerTimeNow() - at, 0, clip.length) -- in step with the props' timeline
	end
	track = loaded
end

-- Lantern light -----------------------------------------------------------------------

-- The light at the lantern's glass (its shape's tip), made the first time its model shows.
local function lampOf(character: Model, model: Model, prop: string, spec: ToolTable.Light): PointLight
	local light = lampFor[character]
	if light == nil then
		light = PropSpot.lamp(model, prop, spec)
		lampFor[character] = light
	end
	return light
end

local function nearerLamp(a: PointLight, b: PointLight): boolean
	return lampDistance[a] < lampDistance[b]
end

local function lightLanterns()
	local most = Quality.at(LIGHTS)
	if #lamps > most then
		table.sort(lamps, nearerLamp)
	end
	for i, light in lamps do
		local on = i <= most
		if light.Enabled ~= on then
			light.Enabled = on
		end
	end
end

-- Characters ------------------------------------------------------------------------------

local function forgetCharacter(character: Model)
	holders[character] = nil
	local connection = watching[character]
	if connection then
		connection:Disconnect()
		watching[character] = nil
	end
	Props.drop(character)
	lampFor[character] = nil
end

local function watchCharacter(character: Model)
	local function changed()
		if character:GetAttribute(Rules.TOOL) ~= nil then
			holders[character] = true
		elseif holders[character] then
			holders[character] = nil
			Props.hide(character)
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
	if slotStale or key ~= slotHeld then
		slotStale = false
		slotHeld = key
		showSlot(key)
	end
	local lens = Rules.def(key)
	local lensFov = lens and lens.use == "lens" and lens.lensFov
	if lensFov then
		lensDepth = Config.BaseFov - lensFov
	end
	local step = dt / LENS_SECONDS
	lensBlend = if lensFov then math.min(1, lensBlend + step) else math.max(0, lensBlend - step)
	local lensShare = smoothstep(lensBlend)
	if lensShare ~= lensShown then
		lensShown = lensShare
		controllers.Hud.setLens(lensShare)
	end

	local since = heldSince
	if since and not wheel.isOpen() and os.clock() - since >= HOLD_SECONDS and character then
		openWheel()
	end
end

function ToolController.lensZoom(): number
	return lensDepth * smoothstep(lensBlend)
end

function ToolController.init(registry)
	controllers = registry
end

function ToolController.start()
	slot = controllers.Hud.slot("Tool", { name = "Tool", order = SLOT_ORDER, side = "items", action = INPUT })
	slot.setVisible(false)
	wheel = controllers.Hud.toolWheel()
	controllers.Hud.spyglass().onClose(function()
		local character = localPlayer.Character
		if character and Rules.held(character) ~= nil then
			Net.send("ToolRequest", "stow")
		end
	end)
	for key, def in ToolTable do
		if def.wheel then
			wheelTools[def.wheel] = key
		end
	end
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
	localPlayer.CharacterRemoving:Connect(forgetClips)
end

return ToolController
