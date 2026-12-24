-- Server bootstrap: remotes, data, hub world, matchmaking, shop.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
Net.Init()
-- Big neon surfaces become plain plastic so the screen isn't blown out.
require(Shared:WaitForChild("Style")).TameNeon(workspace)

local Services = ServerScriptService:WaitForChild("Services")
local DataService = require(Services:WaitForChild("DataService"))
local HubWorld = require(Services:WaitForChild("HubWorld"))
local HubFun = require(Services:WaitForChild("HubFun"))
local MatchService = require(Services:WaitForChild("MatchService"))
local ShopService = require(Services:WaitForChild("ShopService"))
local ProgressService = require(Services:WaitForChild("ProgressService"))
local WinterWorld = require(Services:WaitForChild("WinterWorld"))
local SantaWorld = require(Services:WaitForChild("SantaWorld"))

Players.RespawnTime = 2

local progressHandlers = ProgressService.Init(DataService)
HubFun.OnCoin = ProgressService.LobbyCoin
DataService.Init()
HubWorld.SetServices({ data = DataService })
HubWorld.Build(function(player, gameId)
	if MatchService.IsInMatch(player) then
		return
	end
	if gameId == "quick" then
		gameId = MatchService.QuickPlay(player)
		if gameId then
			Net.Get("HubEvent"):FireClient(player, "QueuedFromPad", { gameId = gameId })
		end
		return
	end
	if MatchService.JoinQueue(player, gameId) then
		Net.Get("HubEvent"):FireClient(player, "QueuedFromPad", { gameId = gameId })
	end
end)
HubFun.Build(workspace:WaitForChild("Hub"), DataService)
-- seasonal dressing only: a problem in it must never stop the game loading
local winterOk, winterErr = pcall(WinterWorld.Init, ProgressService.CollectHuntGift)
if not winterOk then
	warn("[GameNight] winter event failed:", winterErr)
end

local matchHandlers = MatchService.Init(DataService, HubWorld, ProgressService)
local shopHandlers = ShopService.Init(DataService)
-- Surprise Santa visits run in the main hub (needs Hub + DataService + ShopService).
-- Isolated in pcall so a seasonal feature can never stop the game loading.
local santaHandlers = {}
do
	local santaOk, santaRes = pcall(SantaWorld.Init, DataService, ShopService)
	if santaOk and type(santaRes) == "table" then
		santaHandlers = santaRes
	elseif not santaOk then
		warn("[GameNight] Santa visits failed:", santaRes)
	end
end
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
	local handler = matchHandlers[req] or shopHandlers[req] or progressHandlers[req] or santaHandlers[req]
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
