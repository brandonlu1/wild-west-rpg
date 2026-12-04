--!strict
--[[
	UiBridge (server)
	The one door between the placeholder screens and the backends. Every
	button on every screen in Shared/Screens arrives here as an intent
	("Gunsmith.Buy" with {id}); a backend claims the intents it handles and
	pushes data back to the screens.

	Architecture: Core (UI).
	Network: UiIntents in, UiPush out

	For backends (claim intents in init or start):
	  UiBridge.on("Gunsmith.Buy", function(player, payload)
	      -- payload holds only the args Shared/Screens declares, each of its type
	      return true                        -- or false (or nil), "not enough money"
	  end)
	  UiBridge.open(player, "Gunsmith", data)   show a screen with this data
	  UiBridge.set(player, "Money", data)       new data for a surface (shows a hud bit)
	  UiBridge.close(player, "Gunsmith")
	  UiBridge.toast(player, "Bounty paid: $40", tone?)   tone "good" | "bad" | nil
	  UiBridge.moment(player, "LEVEL UP", "Level 13")     the slammed title card
	data has the same shape as the surface's `sample` in Shared/Screens.

	A handler may yield (it runs in its own thread) and its error answers
	"server error" instead of breaking the bridge. An intent with no handler
	answers "no backend yet" and, in Studio, prints which one, so the output
	is a to-do list of backends.

	Status: working (the bridge). The backends behind it are not built.
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Screens = require(ReplicatedStorage.Shared.Screens)

local UiBridge = {}

export type Handler = (Player, { [string]: any }) -> (boolean?, string?)

local handlers: { [string]: Handler } = {}
local IS_STUDIO = RunService:IsStudio()

local function known(id: string)
	assert(Screens.get(id) ~= nil, `UiBridge: no surface '{id}' in Shared/Screens`)
end

function UiBridge.on(intent: string, handler: Handler)
	local info = Screens.intent(intent)
	assert(info ~= nil, `UiBridge: no button asks for '{intent}' (Shared/Screens)`)
	assert(not info.clientOnly, `UiBridge: '{intent}' is handled on the client`)
	assert(handlers[intent] == nil, `UiBridge: '{intent}' already has a handler`)
	handlers[intent] = handler
end

function UiBridge.open(player: Player, id: string, data: { [string]: any }?)
	known(id)
	Net.toPlayer("UiPush", player, "open", id, data)
end

function UiBridge.set(player: Player, id: string, data: { [string]: any })
	known(id)
	Net.toPlayer("UiPush", player, "set", id, data)
end

function UiBridge.close(player: Player, id: string)
	known(id)
	Net.toPlayer("UiPush", player, "close", id)
end

function UiBridge.toast(player: Player, text: string, tone: string?)
	Net.toPlayer("UiPush", player, "toast", text, tone)
end

function UiBridge.moment(player: Player, text: string, sub: string?)
	Net.toPlayer("UiPush", player, "moment", text, sub)
end

local function answer(player: Player, requestId: number, ok: boolean, err: string?)
	if player.Parent then
		Net.toPlayer("UiPush", player, "result", requestId, ok, err)
	end
end

local function onIntent(player: Player, requestId: any, intent: any, payload: any)
	if type(requestId) ~= "number" then
		return
	end
	local cleaned, problem = Screens.clean(intent, payload)
	if cleaned == nil then
		answer(player, requestId, false, problem)
		return
	end
	local handler = handlers[intent]
	if handler == nil then
		if IS_STUDIO then
			print(`[UiBridge] no backend yet: {intent}`, cleaned)
		end
		answer(player, requestId, false, "no backend yet")
		return
	end
	task.spawn(function()
		local ran, ok, err = pcall(handler, player, cleaned)
		if not ran then
			warn(`[UiBridge] {intent} failed: {ok}`)
			answer(player, requestId, false, "server error")
			return
		end
		local refused = ok == false or (ok == nil and err ~= nil)
		answer(player, requestId, not refused, if refused then (err or "refused") else nil)
	end)
end

function UiBridge.init(_registry) end

function UiBridge.start()
	Net.on("UiIntents", onIntent)
end

return UiBridge
