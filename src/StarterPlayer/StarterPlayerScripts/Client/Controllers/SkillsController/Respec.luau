--!strict
--[[
	Respec: the button that resets one column, refunding its points. It takes
	two taps: the first turns it red and asks again for a few seconds. A
	private part of SkillsController.

	  Respec.new(parent, box, words, reset) -> respec
	      words "column": in a column's heading, with the price ("RESET · FREE")
	      words "rail":   under the phone's rail, short ("RESET")
	  respec.render(treeId, spent, price)   hidden while the column has nothing
	                                        to refund; price is "free", "token" or "robux"
]]

local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)

local Glass = Ui.Glass

local CONFIRM_SECONDS = 4
local PRICES = { free = "FREE", token = "1 TOKEN", robux = "ROBUX" }

export type Words = "column" | "rail"
export type Respec = { render: (treeId: string, spent: number, price: string) -> () }

local Respec = {}

function Respec.new(parent: Instance, box: Layouts.Box, words: Words, reset: (treeId: string) -> ()): Respec
	local size = Vector2.new(box.w, box.h)
	local ask = Glass.button(parent, "", "secondary", size, 0)
	local confirm = Glass.button(parent, "", "danger", size, 0)
	for _, b in { ask, confirm } do
		b.root.Position = UDim2.fromOffset(box.x, box.y)
		b.root.ZIndex = 3
		b.label.TextSize = math.min(b.label.TextSize, 13)
	end
	confirm.root.Visible = false

	local shownTree: string? = nil
	local asking = 0 -- which ask is live, so an old timer doesn't close a newer one

	local function calm()
		asking += 1
		confirm.root.Visible = false
		ask.root.Visible = shownTree ~= nil
	end

	ask.button.Activated:Connect(function()
		asking += 1
		local mine = asking
		ask.root.Visible = false
		confirm.root.Visible = true
		task.delay(CONFIRM_SECONDS, function()
			if asking == mine then
				calm()
			end
		end)
	end)
	confirm.button.Activated:Connect(function()
		local treeId = shownTree
		calm()
		if treeId then
			reset(treeId)
		end
	end)

	local function render(treeId: string, spent: number, price: string)
		local changed = treeId ~= shownTree
		shownTree = if spent > 0 then treeId else nil
		ask.label.Text = if words == "rail" then "RESET" else `RESET · {PRICES[price] or price}`
		confirm.label.Text = if words == "rail" then "SURE?" else "TAP AGAIN"
		if changed or shownTree == nil then
			calm()
		end
	end

	return { render = render }
end

return Respec
