--!strict
--[[
	TownPad: the phone pad in town, as on the "HUD, the remaining pieces"
	canvas (design p9). Five seconds out of a fight in town, the pad's fight
	buttons step aside (Pad.clear) and a TALK button takes Fire's place
	while someone or something can be talked to (a ProximityPrompt shows):
	a press is that prompt's, held as long as the finger stays. Sprint and
	Roblox's jump button stay. Phones only.

	Data, from the server's hud bit (ScreenController.claimHud):
	  "TownPad"  { inTown, calm }   calm: seconds since the last fight (counted on here)

	A private part of Hud.
]]

local ProximityPromptService = game:GetService("ProximityPromptService")

local UiFolder = script:FindFirstAncestor("Client").Ui
local HudLayout = require(UiFolder.HudLayout)
local Kit = require(script.Parent.Kit)
local Pad = require(script.Parent.Pad)

local TownPad = {}

local CALM_SECONDS = 5 -- out of a fight this long, the fight buttons step aside
local REASON = "town"
local TOUCHES = { [Enum.UserInputType.Touch] = true, [Enum.UserInputType.MouseButton1] = true }

export type TownPad = {
	set: (data: any?) -> (),
	update: (clock: number) -> (),
}

function TownPad.new(gui: Instance, layout: HudLayout.Layout, pad: Pad.Pad): TownPad?
	local spot = layout.pad.Fire
	if spot == nil then
		return nil
	end
	local group = HudLayout.group(gui, layout.anchors.pad, layout)
	group.Name = "TownPad"
	local talk = Pad.round(group, "Talk", spot, { icon = "talk", label = "Talk", fire = true }, layout.text.pad)
	talk.button.Visible = false

	local shownPrompts: { ProximityPrompt } = {} -- newest last
	local holding: ProximityPrompt? = nil
	local inTown, calmSince = false, 0
	local quiet = false

	local function newestPrompt(): ProximityPrompt?
		for i = #shownPrompts, 1, -1 do
			local prompt = shownPrompts[i]
			if prompt.Parent ~= nil and prompt.Enabled then
				return prompt
			end
			table.remove(shownPrompts, i)
		end
		return nil
	end

	local function release()
		local prompt = holding
		holding = nil
		if prompt then
			prompt:InputHoldEnd()
		end
	end

	talk.button.InputBegan:Connect(function(input: InputObject)
		if TOUCHES[input.UserInputType] and input.UserInputState ~= Enum.UserInputState.Change then
			local prompt = newestPrompt()
			if prompt then
				release()
				holding = prompt
				prompt:InputHoldBegin()
			end
		end
	end)
	talk.button.InputEnded:Connect(function(input: InputObject)
		if TOUCHES[input.UserInputType] then
			release()
		end
	end)
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		table.insert(shownPrompts, prompt)
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
		local at = table.find(shownPrompts, prompt)
		if at then
			table.remove(shownPrompts, at)
		end
		if holding == prompt then
			release()
		end
	end)

	local function paint(clock: number)
		local now = inTown and clock - calmSince >= CALM_SECONDS
		if now ~= quiet then
			quiet = now
			pad.clear(REASON, now)
			if not now then
				release()
			end
		end
		local canTalk = quiet and newestPrompt() ~= nil
		if talk.button.Visible ~= canTalk then
			talk.button.Visible = canTalk
		end
	end

	return {
		set = function(data: any?)
			inTown = type(data) == "table" and data.inTown == true
			local calm = if type(data) == "table" then Kit.num(data.calm) else nil
			calmSince = os.clock() - (calm or CALM_SECONDS)
			paint(os.clock())
		end,
		update = paint,
	}
end

return TownPad
