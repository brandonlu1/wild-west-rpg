--[[
	Net: the networking module. It owns every remote listed in Net.Remotes,
	so no other script creates or looks up a remote by itself.

	Server
	  Net.setup()                          create the remotes (Main calls this first)
	  Net.on(name, fn(player, ...))        handle a client event; flood-limited per player
	  Net.onInvoke(name, fn(player, ...))  answer a client's RemoteFunction call; flood-limited.
	                                       A limited call returns nil, so clients treat nil as "refused".
	  Net.toPlayer(name, player, ...)      send to one player
	  Net.toAll(name, ...)                 send to everyone
	  Net.toAllExcept(name, player, ...)   send to everyone but one player

	Client
	  Net.setup()                          wait for the server's remotes
	  Net.listen(name, fn(...))            handle a server event
	  Net.send(name, ...)                  send an event to the server
	  Net.invoke(name, ...)                call a RemoteFunction and wait for the answer

	The flood limit only stops spam. Every handler still checks its own
	arguments: types, ranges, and whether this player may do it at all.

	Still to build (architecture, "Networking module"):
	  [ ] Batch each frame: queue snapshot entries per player, flush once per Heartbeat
	  [ ] Nearest NPCs first, so a full packet drops the far ones
	  [ ] Pack snapshots into buffers and keep each unreliable send under about 900 bytes
	  [ ] Count bytes sent per player for Metrics
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(script.Remotes)

local FOLDER_NAME = "Remotes"
local CLASS_FOR_KIND = {
	Event = "RemoteEvent",
	Unreliable = "UnreliableRemoteEvent",
	Function = "RemoteFunction",
}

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

-- Flood limit: one bucket of tokens per player per remote, refilled at
-- perMinute / 60 tokens a second, holding at most a tenth of a minute's worth.
local buckets: { [Player]: { [string]: { tokens: number, at: number } } } = {}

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
		Players.PlayerRemoving:Connect(function(player)
			buckets[player] = nil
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
		return handler(player, ...)
	end
end

function Net.toPlayer(name: string, player: Player, ...: any)
	assert(isServer, "Net.toPlayer is server only")
	assert(specFor(name).from ~= "client", `Net: {name} is sent by clients, not by the server`)
	remoteFor(name):FireClient(player, ...)
end

function Net.toAll(name: string, ...: any)
	assert(isServer, "Net.toAll is server only")
	assert(specFor(name).from ~= "client", `Net: {name} is sent by clients, not by the server`)
	remoteFor(name):FireAllClients(...)
end

function Net.toAllExcept(name: string, except: Player, ...: any)
	assert(isServer, "Net.toAllExcept is server only")
	assert(specFor(name).from ~= "client", `Net: {name} is sent by clients, not by the server`)
	local remote = remoteFor(name)
	for _, player in Players:GetPlayers() do
		if player ~= except then
			remote:FireClient(player, ...)
		end
	end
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
