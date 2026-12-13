--!strict
--[[
	Each player's input set for movement, through Roblox's Input Action System
	(Server Authority needs this: InputAction state reaches the server for the
	same simulation frame and is replayed when the client resimulates).

	The server builds it once per player, one InputAction (Bool) for each entry
	in Config.Input.actions:
	  Player.Inputs.PlayContext.Dash, Player.Inputs.PlayContext.Roll
	    Keyboard  the action's keyboard key
	    Gamepad   the action's gamepad button
	    Touch     no key; the client points UIButton at its on-screen button
	    <name>    one more per name in the action's `buttons`: another
	              on-screen button for the same input (the ammo counter
	              is Reload's AmmoCounter)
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
	context.Priority = Config.Input.priority
	context.Sink = false -- every key here also reaches Roblox's controls (Space still jumps)
	context.Parent = folder

	for name, keys in Config.Input.actions do
		local action = Instance.new("InputAction")
		action.Name = name
		action.Type = Enum.InputActionType.Bool
		action.Parent = context

		local function bind(bindingName: string, keyCode: Enum.KeyCode?)
			local binding = Instance.new("InputBinding")
			binding.Name = bindingName
			if keyCode then
				binding.KeyCode = keyCode
			end
			binding.Parent = action
		end
		bind("Keyboard", keys.keyboard)
		bind("Gamepad", keys.gamepad)
		bind("Touch", nil)
		for _, button in keys.buttons or {} do
			bind(button, nil)
		end
	end

	folder.Parent = player
end

-- Finds an action by name without waiting (nil if it isn't there yet).
function Inputs.find(player: Player, name: string): InputAction?
	local folder = player:FindFirstChild(FOLDER)
	local context = folder and folder:FindFirstChild(Config.Input.contextName)
	local action = context and context:FindFirstChild(name)
	if action and action:IsA("InputAction") then
		return action
	end
	return nil
end

-- Client: waits up to `timeout` seconds for a server-built action.
function Inputs.waitFor(player: Player, name: string, timeout: number): InputAction?
	local folder = player:WaitForChild(FOLDER, timeout)
	local context = folder and folder:WaitForChild(Config.Input.contextName, timeout)
	local action = context and context:WaitForChild(name, timeout)
	if action and action:IsA("InputAction") then
		return action
	end
	return nil
end

return Inputs
