--!strict
--[[
	Each player's input set for movement, through Roblox's Input Action System
	(Server Authority needs this: InputAction state reaches the server for the
	same simulation frame and is replayed when the client resimulates).

	The server builds it once per player:
	  Player.Inputs.PlayContext.Dash   InputAction (Bool)
	    Keyboard  Config.Input.keyboard
	    Gamepad   Config.Input.gamepad
	    Touch     no key; the client points UIButton at its on-screen button
]]

local Config = require(script.Parent.Config)

local Inputs = {}

local FOLDER = "Inputs"

function Inputs.build(player: Player)
	if player:FindFirstChild(FOLDER) then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER

	local context = Instance.new("InputContext")
	context.Name = Config.Input.contextName
	context.Parent = folder

	local dash = Instance.new("InputAction")
	dash.Name = Config.Input.dashAction
	dash.Type = Enum.InputActionType.Bool
	dash.Parent = context

	local function bind(name: string, keyCode: Enum.KeyCode?)
		local binding = Instance.new("InputBinding")
		binding.Name = name
		if keyCode then
			binding.KeyCode = keyCode
		end
		binding.Parent = dash
	end
	bind("Keyboard", Config.Input.keyboard)
	bind("Gamepad", Config.Input.gamepad)
	bind("Touch", nil)

	folder.Parent = player
end

-- Finds the dash action without waiting (nil if it isn't there yet).
function Inputs.findDash(player: Player): InputAction?
	local folder = player:FindFirstChild(FOLDER)
	local context = folder and folder:FindFirstChild(Config.Input.contextName)
	local action = context and context:FindFirstChild(Config.Input.dashAction)
	if action and action:IsA("InputAction") then
		return action
	end
	return nil
end

-- Client: waits up to `timeout` seconds for the server-built dash action.
function Inputs.waitForDash(player: Player, timeout: number): InputAction?
	local folder = player:WaitForChild(FOLDER, timeout)
	local context = folder and folder:WaitForChild(Config.Input.contextName, timeout)
	local action = context and context:WaitForChild(Config.Input.dashAction, timeout)
	if action and action:IsA("InputAction") then
		return action
	end
	return nil
end

return Inputs
