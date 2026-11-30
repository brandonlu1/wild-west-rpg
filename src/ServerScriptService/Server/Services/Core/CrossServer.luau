--[[
	CrossServer (server)
	MessagingService: sold notices, posse invites and bounty updates.

	Architecture: Underneath everything.
	Flow: MarketService, posses and bounties publish through it

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Topics for sold notices, posse invites and bounty updates
	  [ ] Stay inside MessagingService limits; batch where possible
]]

local CrossServer = {}

local services -- every other service, by name (set in init)

function CrossServer.init(registry)
	services = registry
end

function CrossServer.start()
end

return CrossServer
