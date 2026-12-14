--!strict
--[[
	Policy (server)
	What Roblox's paid-item rules allow each player (PolicyService), read on
	join for everything that sells or moves paid things. Nothing else calls
	PolicyService.

	Architecture: Underneath everything.
	Flow: PolicyService -> Policy -> Eagles (paid random items), TradeRules (paid item trading)

	Fails closed: until Roblox answers, if it never does, or if an answer
	lacks the flag, the player is not allowed.

	  Policy.paidRandomItemsAllowed(player) -> boolean
	  Policy.paidItemTradingAllowed(player) -> boolean
]]

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")

local Policy = {}

Policy.Needs = {}

local TRIES = 5
local RETRY_SECONDS = 3 -- times the number of the try that failed

local answers: { [Player]: { [string]: any } } = {}

local function read(player: Player)
	for try = 1, TRIES do
		local ok, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
		if player.Parent == nil then
			return -- left while Roblox answered
		end
		if ok and type(info) == "table" then
			answers[player] = info
			return
		end
		warn(`[Policy] couldn't read {player.UserId}'s policy (try {try}): {info}`)
		if try < TRIES then
			task.wait(try * RETRY_SECONDS)
		end
	end
end

function Policy.paidRandomItemsAllowed(player: Player): boolean
	local answer = answers[player]
	return answer ~= nil and answer.ArePaidRandomItemsRestricted == false
end

function Policy.paidItemTradingAllowed(player: Player): boolean
	local answer = answers[player]
	return answer ~= nil and answer.IsPaidItemTradingAllowed == true
end

function Policy.init(_registry) end

function Policy.start()
	Players.PlayerAdded:Connect(read)
	for _, player in Players:GetPlayers() do
		task.spawn(read, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		answers[player] = nil
	end)
end

return Policy
