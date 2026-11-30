--[[
	Groups (server)
	Caravans, bandit gangs, herds and posses move as one.

	Architecture: Groups move as one.
	Flow: 1 Asleep -> 2 Formation -> 3 Fight; when players leave, back to Asleep
	Network: sends GroupSnapshot (one entry per group: anchor, heading, which members are alive)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Asleep: no one near; keep only the route, distance, cargo and guards left
	  [ ] Formation: a player is near; guards hold slots and only the anchor navigates
	  [ ] Fight: shots fired; guards break off, each with its own Brain
	  [ ] Caravans and holdups, stampedes and posses all use this
]]

local Groups = {}

Groups.Needs = { "NpcDirector", "Navigation", "Brain", "Scheduler" }

local services -- every other service, by name (set in init)

function Groups.init(registry)
	services = registry
end

function Groups.start()
end

return Groups
