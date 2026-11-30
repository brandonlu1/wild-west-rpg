--[[
	TradeWindow (client)
	Both sides add items and gold; any change resets both accepts; a final review before confirm.

	Architecture: Trading and auctions.
	Network: sends and listens to TradeRequests

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Two panes: your offer and theirs, items and gold
	  [ ] Any change clears both accepts
	  [ ] A final review screen before confirm
]]

local TradeWindow = {}

local controllers -- every other controller, by name (set in init)

function TradeWindow.init(registry)
	controllers = registry
end

function TradeWindow.start()
end

return TradeWindow
