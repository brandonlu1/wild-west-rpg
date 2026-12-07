--[[
	Net: the networking module. It owns every remote listed in Net.Remotes,
	so no other script creates or looks up a remote by itself.

	Server
	  Net.setup()                          create the remotes (Main calls this first)
	  Net.on(name, fn(player, ...))        handle a client event; flood-limited per player
	  Net.onInvoke(name, fn(player, ...))  answer a client's RemoteFunction call; flood-limited.
	                                       A limited call returns nil, so clients treat nil as "refused".
	  Net.toPlayer(name, player, ...)      send to one player
	  Net.toAll(name, ...)                 send to everyone (not a remote marked onlyNear)
	  Net.toNear(name, near, ...)          send to the players within reach of a point or a
	                                       path (Net/Reach), plus near.also, minus near.except
	  Net.takeBytesSent()                  { [Player]: bytes } each player was sent since the
	                                       last call (Net/WireSize's estimate: remotes only, not
	                                       replication); starts a new count. Its one reader is
	                                       ServerHealth, once a minute. Every send path counts.

	Client
	  Net.setup()                          wait for the server's remotes
	  Net.listen(name, fn(...))            handle a server event
	  Net.send(name, ...)                  send an event to the server
	  Net.invoke(name, ...)                call a RemoteFunction and wait for the answer

	Reach (Net.toNear) is MIN_REACH, or the place's streaming radius when
	StreamingEnabled is on and that is larger: a device past the radius may
	still hold parts streamed in earlier, so a small radius is no limit on
	what it can see. A player is measured from their ReplicationFocus if one
	is set, else their character's root, the spots Roblox streams around.

	The flood limit only stops spam. Every handler still checks its own
	arguments: types, ranges, and whether this player may do it at all.

	Still to build (architecture, "Networking module"):
	  [ ] Batch each frame: queue snapshot entries per player, flush once per Heartbeat
	  [ ] Nearest NPCs first, so a full packet drops the far ones
	  [ ] Pack snapshots into buffers and keep each unreliable send under about 900 bytes
	  [x] Count bytes sent per player for Metrics (Net.takeBytesSent)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Reach = require(script.Reach)
local Remotes = require(script.Remotes)
local WireSize = require(script.WireSize)

local FOLDER_NAME = "Remotes"
local CLASS_FOR_KIND = {
	Event = "RemoteEvent",
	Unreliable = "UnreliableRemoteEvent",
	Function = "RemoteFunction",
}

-- Studs (Roblox's default streaming radius): a tracer farther off is under a pixel wide.
local MIN_REACH = 1024

local Net = {}
Net.Remotes = Remotes

local handled: { [string]: boolean } = {} -- client-sent remotes a service has taken (Net.on)
local warnedUnhandled: { [string]: boolean } = {}

-- A client send no service takes: dropped, said once per remote.
local function unhandled(name: string)
	if not handled[name] and not warnedUnhandled[name] then
		warnedUnhandled[name] = true
		warn(`Net: {name} arrived with no handler (dropped; a service must Net.on it before start() yields)`)
	end
end

local isServer = RunService:IsServer()
local ready = false
local instances: { [string]: any } = {}
local reach = MIN_REACH -- studs an event reaches players from (Net.toNear); set in setup
local audience: { Player } = {} -- Net.toNear's recipients, reused for every send

-- Flood limit: one bucket of tokens per player per remote, refilled at
-- perMinute / 60 tokens a second, holding at most a tenth of a minute's worth.
local buckets: { [Player]: { [string]: { tokens: number, at: number } } } = {}

local bytesSent: { [Player]: number } = {} -- since the last Net.takeBytesSent

local function countSent(player: Player, bytes: number)
	bytesSent[player] = (bytesSent[player] or 0) + bytes
end

-- One send that went to every player in `players`.
local function countSentTo(players: { Player }, ...: any)
	local bytes = WireSize.of(...)
	for _, player in players do
		countSent(player, bytes)
	end
end

-- A RemoteFunction's reply, counted on its way back; trailing nils kept.
local function countReply(player: Player, ...: any): ...any
	countSent(player, WireSize.of(...))
	return ...
end

local function specFor(name: string): Remotes.Spec
	local spec = Remotes[name]
	if spec == nil then
		error(`Net: no remote named {name} (add it to Net.Remotes)`, 3)
	end
	return spec
end

local function remoteFor(name: string): any
	specFor(name)
	if not ready then
		error("Net: call Net.setup() first", 3)
	end
	return instances[name]
end

local function allow(player: Player, name: string, perMinute: number): boolean
	local now = os.clock()
	local burst = math.max(3, perMinute / 10)
	local perPlayer = buckets[player]
	if perPlayer == nil then
		perPlayer = {}
		buckets[player] = perPlayer
	end
	local bucket = perPlayer[name]
	if bucket == nil then
		bucket = { tokens = burst, at = now }
		perPlayer[name] = bucket
	end
	bucket.tokens = math.min(burst, bucket.tokens + (now - bucket.at) * perMinute / 60)
	bucket.at = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

function Net.setup()
	if ready then
		return
	end
	if isServer then
		local folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		for name, spec in Remotes do
			local remote = Instance.new(CLASS_FOR_KIND[spec.kind])
			remote.Name = name
			-- A remote no service handles yet: client sends would queue on the server (and
			-- invokes hang) without these. Net.on adds the real handler; Net.onInvoke replaces this one.
			if spec.from ~= "server" then
				if spec.kind == "Function" then
					(remote :: RemoteFunction).OnServerInvoke = function()
						unhandled(name)
						return nil
					end
				else
					(remote :: RemoteEvent).OnServerEvent:Connect(function()
						unhandled(name)
					end)
				end
			end
			remote.Parent = folder
			instances[name] = remote
		end
		folder.Parent = ReplicatedStorage
		if Workspace.StreamingEnabled then
			reach = math.max(Workspace.StreamingTargetRadius, MIN_REACH)
		end
		Players.PlayerRemoving:Connect(function(player)
			buckets[player] = nil
			bytesSent[player] = nil
		end)
	else
		local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
		for name in Remotes do
			instances[name] = folder:WaitForChild(name)
		end
	end
	ready = true
end

-- Server ------------------------------------------------------------------

function Net.on(name: string, handler: (Player, ...any) -> ())
	local spec = specFor(name)
	assert(isServer, "Net.on is server only")
	assert(spec.from ~= "server", `Net: {name} is sent by the server, not by clients`)
	assert(spec.kind ~= "Function", `Net: {name} is a RemoteFunction; use Net.onInvoke`)
	local perMinute = spec.perMinute or 60
	handled[name] = true
	remoteFor(name).OnServerEvent:Connect(function(player, ...)
		if allow(player, name, perMinute) then
			handler(player, ...)
		end
	end)
end

function Net.onInvoke(name: string, handler: (Player, ...any) -> ...any)
	local spec = specFor(name)
	assert(isServer, "Net.onInvoke is server only")
	assert(spec.kind == "Function", `Net: {name} is not a RemoteFunction; use Net.on`)
	local perMinute = spec.perMinute or 60
	handled[name] = true
	remoteFor(name).OnServerInvoke = function(player, ...)
		if not allow(player, name, perMinute) then
			return nil
		end
		return countReply(player, handler(player, ...))
	end
end

function Net.toPlayer(name: string, player: Player, ...: any)
	assert(isServer, "Net.toPlayer is server only")
	assert(specFor(name).from ~= "client", `Net: {name} is sent by clients, not by the server`)
	remoteFor(name):FireClient(player, ...)
	countSent(player, WireSize.of(...))
end

function Net.toAll(name: string, ...: any)
	assert(isServer, "Net.toAll is server only")
	local spec = specFor(name)
	assert(spec.from ~= "client", `Net: {name} is sent by clients, not by the server`)
	assert(not spec.onlyNear, `Net: {name} is marked onlyNear; send it with Net.toNear`)
	remoteFor(name):FireAllClients(...)
	countSentTo(Players:GetPlayers(), ...)
end

function Net.takeBytesSent(): { [Player]: number }
	assert(isServer, "Net.takeBytesSent is server only")
	local taken = bytesSent
	bytesSent = {}
	return taken
end

-- Where a player's device sees from, as Roblox streams around it; nil while
-- they have neither a focus nor a character.
local function focusOf(player: Player): Vector3?
	local focus = player.ReplicationFocus
	if focus and focus:IsA("PVInstance") then
		return (focus :: PVInstance):GetPivot().Position
	end
	local character = player.Character
	local root = character and character.PrimaryPart
	return if root then root.Position else nil
end

function Net.toNear(name: string, near: Reach.Near, ...: any)
	assert(isServer, "Net.toNear is server only")
	-- error() rather than assert: this runs for every shot, and assert builds its message every time.
	if specFor(name).from == "client" then
		error(`Net: {name} is sent by clients, not by the server`, 2)
	end
	if typeof(near.at) ~= "Vector3" or (near.to ~= nil and typeof(near.to) ~= "Vector3") then
		error(`Net.toNear: {name} needs near.at (and near.to, if given) as a Vector3`, 2)
	end
	local remote = remoteFor(name)
	local players = Players:GetPlayers()
	table.clear(audience)
	for _, player in players do
		if Reach.includes(near, player, focusOf(player), reach) then
			table.insert(audience, player)
		end
	end
	if #audience == 0 then
		return
	end
	if #audience == #players then
		remote:FireAllClients(...) -- everyone is in reach: one send
	else
		for _, player in audience do
			remote:FireClient(player, ...)
		end
	end
	countSentTo(audience, ...)
end

-- Client ------------------------------------------------------------------

function Net.listen(name: string, handler: (...any) -> ())
	assert(not isServer, "Net.listen is client only")
	assert(specFor(name).from ~= "client", `Net: {name} is sent by clients, not by the server`)
	remoteFor(name).OnClientEvent:Connect(handler)
end

function Net.send(name: string, ...: any)
	assert(not isServer, "Net.send is client only")
	local spec = specFor(name)
	assert(spec.from ~= "server", `Net: {name} is sent by the server, not by clients`)
	assert(spec.kind ~= "Function", `Net: {name} is a RemoteFunction; use Net.invoke`)
	remoteFor(name):FireServer(...)
end

function Net.invoke(name: string, ...: any): ...any
	assert(not isServer, "Net.invoke is client only")
	assert(specFor(name).kind == "Function", `Net: {name} is not a RemoteFunction; use Net.send`)
	return remoteFor(name):InvokeServer(...)
end

return Net
