-- Remote plumbing. The server creates the remotes once (Net.Init()); clients
-- just call Net.Get(name), which waits for them.
--
--   GameEvent   (RemoteEvent)    server -> client : (msg: string, payload: any)
--                                 sent by the running game session only.
--   GameAction  (RemoteEvent)    client -> server : (action: string, data: any)
--                                 routed by MatchService to the player's session.
--   HubEvent    (RemoteEvent)    server -> client : (msg: string, payload: any)
--                                 queue status, MatchStart, MatchEnd, profile,
--                                 toasts, rewards.
--   HubRequest  (RemoteFunction) client -> server : (req: string, data: any) -> result
--                                 queue join/leave, shop buy/equip, daily claim, spin.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = {}

local SPEC = {
	GameEvent = "RemoteEvent",
	GameAction = "RemoteEvent",
	HubEvent = "RemoteEvent",
	HubRequest = "RemoteFunction",
}

local function folder(): Folder
	if RunService:IsServer() then
		local f = ReplicatedStorage:FindFirstChild("Remotes")
		if not f then
			f = Instance.new("Folder")
			f.Name = "Remotes"
			f.Parent = ReplicatedStorage
		end
		return f :: Folder
	end
	return ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

function Net.Init()
	assert(RunService:IsServer(), "Net.Init is server-only")
	local f = folder()
	for name, class in pairs(SPEC) do
		if not f:FindFirstChild(name) then
			local r = Instance.new(class)
			r.Name = name
			r.Parent = f
		end
	end
end

function Net.Get(name: string): any
	assert(SPEC[name], "Unknown remote " .. tostring(name))
	local f = folder()
	if RunService:IsServer() then
		return f:FindFirstChild(name)
	end
	return f:WaitForChild(name)
end

return Net
