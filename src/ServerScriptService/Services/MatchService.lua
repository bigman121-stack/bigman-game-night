-- Queues, bot-fill, arena allocation, session lifecycle, input routing and
-- end-of-match rewards. See ARCHITECTURE.md for the game-module contract.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Monetization = require(Shared:WaitForChild("Monetization"))
local Net = require(Shared:WaitForChild("Net"))

local MatchService = {}
local DataService
local HubWorld

local HubEvent
local GameEvent

-- queues[gameId] = { players = {Player...}, countdown = number|nil }
local queues = {}
-- matches[matchId] = match ; playerMatch[player] = match
local matches = {}
local playerMatch: { [Player]: any } = {}
local arenaUsed = {}
local nextMatchId = 1

local arenasFolder = Instance.new("Folder")
arenasFolder.Name = "Arenas"
arenasFolder.Parent = workspace

local function log(...)
	print("[MatchService]", ...)
end

local function queueOf(player: Player)
	for id, q in pairs(queues) do
		if table.find(q.players, player) then
			return id, q
		end
	end
	return nil, nil
end

local function removeFromQueues(player: Player)
	for _, q in pairs(queues) do
		local i = table.find(q.players, player)
		if i then
			table.remove(q.players, i)
		end
	end
end

local function queueSnapshot()
	local out = {}
	for _, g in ipairs(Config.Games) do
		local q = queues[g.id]
		out[g.id] = { count = #q.players, max = g.maxPlayers, countdown = q.countdown or -1 }
	end
	return out
end

local function broadcastQueues()
	local snap = queueSnapshot()
	for _, plr in ipairs(Players:GetPlayers()) do
		local id = queueOf(plr)
		HubEvent:FireClient(plr, "Queues", { queues = snap, mine = id or "" })
	end
	if HubWorld then
		HubWorld.UpdatePortals(snap)
	end
end

function MatchService.JoinQueue(player: Player, gameId: string)
	local g = Config.GetGame(gameId)
	if not g or playerMatch[player] then
		return false
	end
	if queueOf(player) == gameId then
		return false -- already queued here; don't lose their place
	end
	removeFromQueues(player)
	table.insert(queues[gameId].players, player)
	broadcastQueues()
	return true
end

function MatchService.LeaveQueue(player: Player)
	removeFromQueues(player)
	broadcastQueues()
end

function MatchService.IsInMatch(player: Player): boolean
	return playerMatch[player] ~= nil
end

local function allocArena(): number?
	for i = 1, Config.MaxArenas do
		if not arenaUsed[i] then
			arenaUsed[i] = true
			return i
		end
	end
	return nil
end

local function arenaCFrame(slot: number): CFrame
	local cols = 6
	local col = (slot - 1) % cols
	local row = math.floor((slot - 1) / cols)
	local o = Config.ArenaOrigin
	return CFrame.new(o.X + (col - (cols - 1) / 2) * Config.ArenaSpacing, o.Y, o.Z + row * Config.ArenaSpacing)
end

local function pickBotNames(n: number, rng: Random)
	local pool = table.clone(Config.BotNames)
	local out = {}
	for _ = 1, n do
		if #pool == 0 then
			pool = table.clone(Config.BotNames)
		end
		table.insert(out, table.remove(pool, rng:NextInteger(1, #pool)))
	end
	return out
end

local function setMovement(player: Player, canMove: boolean)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = canMove and 16 or 0
		hum.UseJumpPower = true
		hum.JumpPower = canMove and 50 or 0
	end
end

local function teleportChar(player: Player, cf: CFrame)
	local char = player.Character
	if char and char.PrimaryPart then
		char:PivotTo(cf)
	elseif char then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root then
			(root :: BasePart).CFrame = cf
		end
	end
end

local function sendHome(player: Player)
	setMovement(player, true)
	-- games may anchor/seat characters; always release them on the way home
	local char = player.Character
	if char then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			root.Anchored = false
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.Sit = false
			hum.PlatformStand = false
		end
	end
	if HubWorld then
		teleportChar(player, HubWorld.SpawnCFrame())
	end
end

local function publicSeats(match)
	local out = {}
	for i, s in ipairs(match.seats) do
		out[i] = { index = s.index, name = s.name, isBot = s.isBot, userId = s.userId or 0, color = s.color }
	end
	return out
end

local function endMatch(match, ranking)
	if match.ended then
		return
	end
	match.ended = true
	local g = match.def

	-- sanitise ranking: every seat exactly once
	local seen, clean = {}, {}
	if type(ranking) == "table" then
		for _, idx in ipairs(ranking) do
			if type(idx) == "number" and match.seats[idx] and not seen[idx] then
				seen[idx] = true
				table.insert(clean, idx)
			end
		end
	end
	for i = 1, #match.seats do
		if not seen[i] then
			table.insert(clean, i)
		end
	end

	local standings = {}
	for place, idx in ipairs(clean) do
		local s = match.seats[idx]
		table.insert(standings, { place = place, name = s.name, isBot = s.isBot, color = s.color, seat = idx })
	end

	local humansAtStart = match.humansAtStart
	for place, idx in ipairs(clean) do
		local s = match.seats[idx]
		local plr = s.player
		if plr and plr.Parent and playerMatch[plr] == match then
			local coins = Config.Rewards.placeCoins[place] or 10
			local xp = Config.Rewards.placeXP[place] or 30
			if humansAtStart <= 1 then
				coins = math.floor(coins * Config.Rewards.vsBotMultiplier)
				xp = math.floor(xp * Config.Rewards.vsBotMultiplier)
			end
			local vip = DataService.HasPass(plr, "VIP")
			if vip then
				coins *= Monetization.VIPCoinMultiplier
			end
			if DataService.HasPass(plr, "DoubleXP") then
				xp *= Monetization.DoubleXPMultiplier
			end
			DataService.AddCoins(plr, coins)
			local levels = DataService.AddXP(plr, xp)
			DataService.RecordResult(plr, g.id, place)
			HubEvent:FireClient(plr, "MatchEnd", {
				gameId = g.id,
				gameName = g.name,
				place = place,
				standings = standings,
				coins = coins,
				xp = xp,
				levelsGained = levels,
				vip = vip,
			})
			DataService.Push(plr)
		end
	end

	-- Results screen time, then everyone home and clean up.
	task.delay(7, function()
		for _, s in ipairs(match.seats) do
			local plr = s.player
			if plr and playerMatch[plr] == match then
				playerMatch[plr] = nil
				if plr.Parent then
					sendHome(plr)
				end
			end
		end
		if match.session and match.session.Destroy then
			local ok, err = pcall(match.session.Destroy, match.session)
			if not ok then
				warn("[MatchService] Destroy error", g.id, err)
			end
		end
		for _, c in ipairs(match.connections) do
			c:Disconnect()
		end
		match.folder:Destroy()
		arenaUsed[match.slot] = nil
		matches[match.id] = nil
	end)
end

local function startMatch(g, humans: { Player })
	local slot = allocArena()
	if not slot then
		for _, plr in ipairs(humans) do
			HubEvent:FireClient(plr, "Toast", { text = "All tables are busy — retrying...", kind = "bad" })
		end
		return false
	end
	local rng = Random.new()
	local matchId = nextMatchId
	nextMatchId += 1

	local folder = Instance.new("Folder")
	folder.Name = "Match_" .. matchId .. "_" .. g.id
	folder.Parent = arenasFolder

	local seats = {}
	for _, plr in ipairs(humans) do
		table.insert(seats, {
			index = #seats + 1,
			name = plr.DisplayName,
			isBot = false,
			player = plr,
			userId = plr.UserId,
		})
	end
	local botCount = g.botFill and (g.maxPlayers - #seats) or 0
	-- Chess and duels need at least 2 seats; everything else fills to max.
	for _, name in ipairs(pickBotNames(botCount, rng)) do
		table.insert(seats, { index = #seats + 1, name = name, isBot = true })
	end
	for i, s in ipairs(seats) do
		s.color = Config.SeatColors[((i - 1) % #Config.SeatColors) + 1]
	end

	local match = {
		id = matchId,
		def = g,
		slot = slot,
		folder = folder,
		seats = seats,
		origin = arenaCFrame(slot),
		connections = {},
		lastCFrame = {},
		frozen = {},
		humansAtStart = #humans,
	}
	matches[matchId] = match

	local ctx = {}
	ctx.gameId = g.id
	ctx.matchId = matchId
	ctx.origin = match.origin
	ctx.folder = folder
	ctx.seats = seats
	ctx.rng = rng
	function ctx.send(seatIndex: number, msg: string, payload: any)
		local s = seats[seatIndex]
		if s and s.player and s.player.Parent and playerMatch[s.player] == match then
			GameEvent:FireClient(s.player, msg, payload)
		end
	end
	function ctx.broadcast(msg: string, payload: any)
		for _, s in ipairs(seats) do
			if s.player and s.player.Parent and playerMatch[s.player] == match then
				GameEvent:FireClient(s.player, msg, payload)
			end
		end
	end
	function ctx.teleport(seatIndex: number, cf: CFrame)
		local s = seats[seatIndex]
		if s and s.player then
			match.lastCFrame[s.player] = cf
			teleportChar(s.player, cf)
		end
	end
	function ctx.setMovement(seatIndex: number, canMove: boolean)
		local s = seats[seatIndex]
		if s and s.player then
			match.frozen[s.player] = not canMove
			setMovement(s.player, canMove)
		end
	end
	function ctx.getCosmetic(seatIndex: number, slotName: string)
		local s = seats[seatIndex]
		local id
		if s and s.player then
			id = DataService.GetEquipped(s.player, slotName)
		else
			-- bots get a random owned-by-default or shop item for variety
			local list = Config.Cosmetics[slotName]
			if list then
				local item = list[rng:NextInteger(1, math.min(#list, 3))]
				id = item.id
			end
		end
		return Config.GetCosmetic(slotName, id or "")
	end
	function ctx.finish(ranking)
		task.defer(endMatch, match, ranking)
	end

	for _, plr in ipairs(humans) do
		playerMatch[plr] = match
		removeFromQueues(plr)
		-- respawned characters go back to where the game put them
		table.insert(
			match.connections,
			plr.CharacterAdded:Connect(function()
				task.wait(0.2)
				if playerMatch[plr] ~= match or match.ended then
					return
				end
				local cf = match.lastCFrame[plr]
				if cf then
					teleportChar(plr, cf)
				end
				if match.frozen[plr] then
					setMovement(plr, false)
				end
				GameEvent:FireClient(plr, "CharacterRespawned", {})
			end)
		)
	end

	-- Release per-match listeners and restore players if startup fails.
	local function cancelStart()
		for _, connection in ipairs(match.connections) do
			connection:Disconnect()
		end
		for _, plr in ipairs(humans) do
			if playerMatch[plr] == match then
				playerMatch[plr] = nil
				if plr.Parent then
					sendHome(plr)
				end
			end
		end
		folder:Destroy()
		arenaUsed[slot] = nil
		matches[matchId] = nil
	end

	local ServerGames = ServerScriptService:WaitForChild("Games")
	local moduleScript = ServerGames:FindFirstChild(g.serverModule)
	if not moduleScript then
		warn("[MatchService] missing server module", g.serverModule)
		cancelStart()
		for _, plr in ipairs(humans) do
			if plr.Parent then
				HubEvent:FireClient(plr, "Toast", { text = g.name .. " is coming soon!", kind = "bad" })
			end
		end
		return true
	end

	local okReq, GameModule = pcall(require, moduleScript)
	local okNew, session = false, nil
	if okReq then
		okNew, session = pcall(GameModule.new, ctx)
	end
	if not okReq or not okNew or not session then
		warn("[MatchService] failed to start", g.id, okReq and session or GameModule)
		cancelStart()
		for _, plr in ipairs(humans) do
			if plr.Parent then
				HubEvent:FireClient(plr, "Toast", { text = "Couldn't start " .. g.name .. " — sorry!", kind = "bad" })
			end
		end
		return true
	end
	match.session = session

	local seatsPublic = publicSeats(match)
	for _, s in ipairs(seats) do
		if s.player then
			HubEvent:FireClient(s.player, "MatchStart", {
				gameId = g.id,
				gameName = g.name,
				clientModule = g.clientModule,
				matchId = matchId,
				seatIndex = s.index,
				seats = seatsPublic,
				origin = match.origin,
				folder = folder,
			})
		end
	end
	log(("match %d %s started: %d humans, %d bots"):format(matchId, g.id, #humans, botCount))

	-- Give clients a moment to load their module before the game starts.
	task.delay(1.5, function()
		if match.ended then
			return
		end
		local ok, err = pcall(session.Start, session)
		if not ok then
			warn("[MatchService] Start error", g.id, err)
			endMatch(match, nil)
		end
	end)
	return true
end

local function onGameAction(player: Player, action: any, data: any)
	local match = playerMatch[player]
	if not match or match.ended or not match.session or type(action) ~= "string" then
		return
	end
	local seatIndex
	for i, s in ipairs(match.seats) do
		if s.player == player then
			seatIndex = i
		end
	end
	if not seatIndex then
		return
	end
	local ok, err = pcall(match.session.OnAction, match.session, player, seatIndex, action, data)
	if not ok then
		warn("[MatchService] OnAction error", match.def.id, action, err)
	end
end

local function onPlayerLeaving(player: Player)
	removeFromQueues(player)
	local match = playerMatch[player]
	playerMatch[player] = nil
	if match and not match.ended then
		for i, s in ipairs(match.seats) do
			if s.player == player then
				s.player = nil
				s.isBot = true
				s.name = s.name .. " (bot)"
				if match.session and match.session.OnPlayerLeft then
					local ok, err = pcall(match.session.OnPlayerLeft, match.session, player, i)
					if not ok then
						warn("[MatchService] OnPlayerLeft error", err)
					end
				end
			end
		end
		-- No humans left? end it quietly.
		local anyHuman = false
		for _, s in ipairs(match.seats) do
			if s.player then
				anyHuman = true
			end
		end
		if not anyHuman then
			endMatch(match, nil)
		end
	end
	broadcastQueues()
end

-- Queue tick: countdowns + starting matches.
local function tick()
	local changed = false
	for _, g in ipairs(Config.Games) do
		local q = queues[g.id]
		-- prune dead entries
		for i = #q.players, 1, -1 do
			local plr = q.players[i]
			if not plr.Parent or playerMatch[plr] then
				table.remove(q.players, i)
				changed = true
			end
		end
		if #q.players >= g.minHumans then
			if #q.players >= g.maxPlayers then
				q.countdown = math.min(q.countdown or 3, 3)
			end
			if not q.countdown then
				q.countdown = g.countdown
			else
				q.countdown -= 1
			end
			changed = true
			if q.countdown <= 0 then
				local humans = {}
				for i = 1, math.min(#q.players, g.maxPlayers) do
					table.insert(humans, q.players[i])
				end
				q.countdown = nil
				if startMatch(g, humans) then
					for _, plr in ipairs(humans) do
						local i = table.find(q.players, plr)
						if i then
							table.remove(q.players, i)
						end
					end
				end
			end
		elseif q.countdown then
			q.countdown = nil
			changed = true
		end
	end
	if changed then
		broadcastQueues()
	end
end

function MatchService.Init(dataService, hubWorld)
	DataService = dataService
	HubWorld = hubWorld
	HubEvent = Net.Get("HubEvent")
	GameEvent = Net.Get("GameEvent")
	for _, g in ipairs(Config.Games) do
		queues[g.id] = { players = {}, countdown = nil }
	end
	Net.Get("GameAction").OnServerEvent:Connect(onGameAction)
	Players.PlayerRemoving:Connect(onPlayerLeaving)
	Players.PlayerAdded:Connect(function(plr)
		task.wait(2)
		if plr.Parent then
			HubEvent:FireClient(plr, "Queues", { queues = queueSnapshot(), mine = "" })
		end
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			local ok, err = pcall(tick)
			if not ok then
				warn("[MatchService] tick error", err)
			end
		end
	end)

	local handlers = {}
	function handlers.JoinQueue(player: Player, data)
		if type(data) ~= "table" or type(data.gameId) ~= "string" then
			return { ok = false }
		end
		if playerMatch[player] then
			return { ok = false, msg = "Finish your match first!" }
		end
		local currentId = queueOf(player)
		if currentId == data.gameId then
			return { ok = true }
		end
		return { ok = MatchService.JoinQueue(player, data.gameId) }
	end
	function handlers.LeaveQueue(player: Player)
		MatchService.LeaveQueue(player)
		return { ok = true }
	end
	function handlers.StartNow(player: Player)
		-- "Play with bots now" — skip the rest of the countdown.
		local id, q = queueOf(player)
		if id and q and q.countdown then
			q.countdown = math.min(q.countdown, 1)
		end
		return { ok = id ~= nil }
	end
	function handlers.Forfeit(player: Player)
		local match = playerMatch[player]
		if match and not match.ended then
			onPlayerLeaving(player) -- seat becomes a bot
			playerMatch[player] = nil
			sendHome(player)
			HubEvent:FireClient(player, "MatchAborted", {})
		end
		return { ok = true }
	end
	return handlers
end

return MatchService
