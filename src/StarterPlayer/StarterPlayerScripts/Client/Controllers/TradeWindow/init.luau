--!strict
--[[
	TradeWindow: the Trade screen as a window in the menu shell's glass (built
	2026-12-15). Both offers side by side, your bag below, one button. The
	server (Trading/TradeService) decides everything: this sends serials and
	draws what it pushes back.

	  a bag tile       Trade.Add {serial}
	  your offer tile  Trade.Remove {serial} (takes it back)
	  the button       Trade.Confirm {rev}: the offers this window shows
	  the X            ScreenController.dismiss: Trade.Cancel

	Any change clears both confirms; both confirmed starts the 3-second lock,
	which the button counts down. A refusal comes back in Rules' words as a
	toast. The dev list's sample trades with nobody.

	Needs ScreenController.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local UiFolder = script:FindFirstAncestor("Client").Ui
local HudLayout = require(UiFolder.HudLayout)
local Layouts = require(script.Layout)
local View = require(script.View)

local TradeWindow = {}
TradeWindow.Needs = { "ScreenController" }

local SCREEN = "Trade"
local DISPLAY_ORDER = 12 -- with the other screens, under the toasts (Notices)

local controllers -- every other controller, by name (set in init)

function TradeWindow.init(registry)
	controllers = registry
end

function TradeWindow.start()
	local screens = controllers.ScreenController
	local hud = HudLayout.current()
	local layout = Layouts[hud.name]
	assert(layout, "TradeWindow: no layout for this screen")
	local gui = HudLayout.screen("TradeWindow", DISPLAY_ORDER)

	local data: View.Data? = nil
	local sample = false

	local function send(intent: string, payload: { [string]: any })
		if sample then
			return
		end
		screens.request(intent, payload, function(ok: boolean, err: string?)
			if not ok and err ~= "timeout" then
				screens.toast(screens.describe(intent, err), "bad")
			end
		end)
	end

	local view = View.new(gui, hud, layout, {
		offer = function(serial: string)
			send("Trade.Add", { serial = serial })
		end,
		takeBack = function(serial: string)
			send("Trade.Remove", { serial = serial })
		end,
		confirm = function()
			local d = data
			if d then
				send("Trade.Confirm", { rev = d.rev })
			end
		end,
		close = function()
			screens.dismiss(SCREEN)
		end,
	})

	local stepping: RBXScriptConnection? = nil
	screens.claimScreen(SCREEN, {
		show = function(newData: any, isSample: boolean)
			data = newData
			sample = isSample
			view.show(newData, os.clock())
			if stepping == nil then
				stepping = RunService.RenderStepped:Connect(function()
					view.step(os.clock())
				end)
			end
		end,
		hide = function()
			data = nil
			view.hide()
			if stepping then
				stepping:Disconnect()
				stepping = nil
			end
		end,
	})
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

return TradeWindow
