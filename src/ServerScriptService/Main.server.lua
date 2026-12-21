-- Server bootstrap: remotes, data, hub world, matchmaking, shop.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
Net.Init()

local Services = ServerScriptService:WaitForChild("Services")
local DataService = require(Services:WaitForChild("DataService"))
local HubWorld = require(Services:WaitForChild("HubWorld"))
local MatchService = require(Services:WaitForChild("MatchService"))
local ShopService = require(Services:WaitForChild("ShopService"))

Players.RespawnTime = 2

DataService.Init()
HubWorld.Build(function(player, gameId)
	if MatchService.IsInMatch(player) then
		return
	end
	if MatchService.JoinQueue(player, gameId) then
		Net.Get("HubEvent"):FireClient(player, "QueuedFromPad", { gameId = gameId })
	end
end)

local matchHandlers = MatchService.Init(DataService, HubWorld)
local shopHandlers = ShopService.Init(DataService)
HubWorld.StartLeaderboardLoop(function()
	return ShopService.cachedTop or {}
end)

-- One RemoteFunction for every hub request, with a light per-player rate limit.
local lastCall: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(p)
	lastCall[p] = nil
end)

Net.Get("HubRequest").OnServerInvoke = function(player: Player, req: any, data: any)
	if type(req) ~= "string" then
		return { ok = false }
	end
	local now = os.clock()
	if lastCall[player] and now - lastCall[player] < 0.15 then
		return { ok = false, msg = "Slow down!" }
	end
	lastCall[player] = now
	if not DataService.WaitFor(player, 10) then
		return { ok = false, msg = "Still loading your data..." }
	end
	if req == "GetProfile" then
		DataService.Push(player)
		return { ok = true }
	end
	local handler = matchHandlers[req] or shopHandlers[req]
	if not handler then
		return { ok = false }
	end
	local ok, result = pcall(handler, player, data)
	if not ok then
		warn("[HubRequest]", req, result)
		return { ok = false, msg = "Something went wrong" }
	end
	return result
end

print("[GameNight] server ready")
