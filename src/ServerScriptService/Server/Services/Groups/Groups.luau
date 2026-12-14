--!strict
--[[
	Groups (server)
	Caravans, bandit gangs, herds and posses move as one.

	Architecture: Groups move as one.
	Flow: 1 Asleep -> 2 Formation -> 3 Fight; when players leave, back to Asleep
	Network: sends GroupSnapshot (one entry per group: anchor, heading, which members are alive)

	Packs: creatures that fight together and take turns going in (a den of
	wolves: one bites at a time while the rest hold off).

	  Groups.pack() -> Pack                a new, empty pack
	  Groups.join(pack, member)
	  Groups.leave(pack, member)
	  Groups.othersBusy(pack, member, busy) -> boolean
	      whether another member is busy(other) now (its turn to attack);
	      a member knocked out or gone (state "down" or "gone") never is

	To build:
	  [ ] Asleep: no one near; keep only the route, distance, cargo and guards left
	  [ ] Formation: a player is near; guards hold slots and only the anchor navigates
	  [ ] Fight: shots fired; guards break off, each with its own Brain
	  [ ] Caravans and holdups, stampedes and posses all use this
]]

local Groups = {}

Groups.Needs = {}

export type Member = { state: string }
export type Pack = { members: { any } }

local OUT_OF_PLAY = { down = true, gone = true }

function Groups.pack(): Pack
	return { members = {} }
end

function Groups.join(pack: Pack, member: Member)
	assert(table.find(pack.members, member) == nil, "Groups: already in this pack")
	table.insert(pack.members, member)
end

function Groups.leave(pack: Pack, member: Member)
	local index = table.find(pack.members, member)
	if index then
		table.remove(pack.members, index)
	end
end

function Groups.othersBusy(pack: Pack, member: Member, busy: (other: any) -> boolean): boolean
	for _, other in pack.members do
		if other ~= member and not OUT_OF_PLAY[other.state] and busy(other) then
			return true
		end
	end
	return false
end

function Groups.init(_registry) end

function Groups.start() end

return Groups
