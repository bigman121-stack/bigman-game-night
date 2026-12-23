-- Daily quests, playtime gifts, level rewards and first-match bonuses.
-- Tuning lives in Shared/Progression.lua. All progress is counted and paid
-- here on the server; the client only asks to claim.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnalyticsService = game:GetService("AnalyticsService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Monetization = require(Shared:WaitForChild("Monetization"))
local Progression = require(Shared:WaitForChild("Progression"))
local Net = require(Shared:WaitForChild("Net"))

local ProgressService = {}
local DataService
local TICK = 5 -- seconds between playtime updates

local function today(): number
	return os.time() // 86400
end

local function toast(player: Player, text: string)
	Net.Get("HubEvent"):FireClient(player, "Toast", { text = text, kind = "good" })
end

-- Funnel for Creator Dashboard > Analytics: shows where new players drop off.
local function funnel(player: Player, step: number, name: string)
	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

-- Rolls quests + gifts over at 00:00 UTC. Safe to call any time.
local function ensureDay(player: Player, p)
	local day = today()
	if p.quests.day ~= day then
		p.quests = { day = day, list = Progression.RollQuests(player.UserId, day), bonusPaid = false }
	end
	if p.gifts.day ~= day then
		p.gifts = { day = day, seconds = 0, claimed = {} }
	end
	if p.winterGifts.day ~= day then
		p.winterGifts = { day = day, found = {} }
	end
end

local function grant(player: Player, reward)
	local p = DataService.Get(player)
	if reward.coins then
		DataService.AddCoins(player, reward.coins)
	end
	if reward.spins then
		p.spins += reward.spins
	end
	if reward.item then
		DataService.GiveItem(player, reward.item.slot, reward.item.id)
	end
	if reward.xp then
		local xp = reward.xp
		if DataService.HasPass(player, "DoubleXP") then
			xp *= Monetization.DoubleXPMultiplier
		end
		if DataService.AddXP(player, xp) > 0 then
			toast(player, ("LEVEL %d! Check REWARDS for what you unlocked"):format(p.level))
		end
	end
end

-- Adds progress to matching quests. Returns the ones that changed.
local function advance(player: Player, kind: string, gameId: string?)
	local p = DataService.Get(player)
	local changed = {}
	if not p then
		return changed
	end
	ensureDay(player, p)
	for _, q in ipairs(p.quests.list) do
		if q.kind == kind and q.progress < q.goal then
			local count = true
			if kind == "game" then
				count = q.game == gameId
			elseif kind == "different" and gameId then
				q.seen = q.seen or {}
				count = not q.seen[gameId]
				q.seen[gameId] = true
			end
			if count then
				q.progress += 1
				table.insert(changed, { text = q.text, progress = q.progress, goal = q.goal })
			end
		end
	end
	return changed
end

-- Called by HubFun when a lobby coin is picked up.
function ProgressService.LobbyCoin(player: Player)
	for _, c in ipairs(advance(player, "coin")) do
		if c.progress >= c.goal then
			toast(player, "Quest done: " .. c.text .. "! Claim it in REWARDS")
		end
	end
end

-- Winter gift hunt: called by WinterWorld when a player touches a present.
-- Each gift pays once per player per day.
function ProgressService.CollectHuntGift(player: Player, giftId: string)
	local p = DataService.Get(player)
	if not p or not Config.EventActive(os.time()) then
		return
	end
	ensureDay(player, p)
	local found = p.winterGifts.found
	if found[giftId] then
		return
	end
	found[giftId] = true
	local count = 0
	for _ in pairs(found) do
		count += 1
	end
	local event = Config.Event
	local hubEvent = Net.Get("HubEvent")
	DataService.AddCoins(player, event.giftCoins)
	hubEvent:FireClient(player, "GiftFound", { count = count, total = event.giftsPerDay, coins = event.giftCoins })
	if count == event.giftsPerDay then
		DataService.AddCoins(player, event.allGiftsCoins)
		local isNew = not DataService.Owns(player, "title", event.allGiftsTitle)
		DataService.GiveItem(player, "title", event.allGiftsTitle)
		hubEvent:FireClient(player, "Celebrate", { text = "ALL GIFTS FOUND!" })
		toast(player, ("+%d bonus coins%s"):format(event.allGiftsCoins, isNew and " and the Snow Scout title! Wear it from the SHOP" or "!"))
	end
	DataService.Push(player)
end

-- Called by MatchService for every human who finishes a match (before
-- RecordResult). Pays first-match bonuses; returns extras for the results card.
function ProgressService.MatchFinished(player: Player, gameId: string, place: number, seatCount: number)
	local p = DataService.Get(player)
	if not p then
		return { bonuses = {}, quests = {} }
	end
	ensureDay(player, p)
	local bonuses = {}
	local function bonus(text: string, coins: number)
		DataService.AddCoins(player, coins)
		table.insert(bonuses, { text = text, coins = coins })
	end
	if p.played == 0 then
		bonus("First match ever!", Progression.FirstEverBonus)
	elseif p.firstMatchDay ~= today() then
		bonus("First match today", Progression.FirstTodayBonus)
	end
	p.firstMatchDay = today()
	p.playedBy[gameId] = (p.playedBy[gameId] or 0) + 1

	local quests = {}
	local function add(kind: string)
		for _, c in ipairs(advance(player, kind, gameId)) do
			table.insert(quests, c)
		end
	end
	add("play")
	add("game")
	add("different")
	if place <= math.ceil(seatCount / 2) then
		add("tophalf")
	end
	if place == 1 then
		add("win")
	end

	if p.played == 0 then
		funnel(player, 4, "Finished first match")
	elseif p.played == 1 then
		funnel(player, 5, "Finished second match")
	end
	pcall(function()
		AnalyticsService:LogCustomEvent(player, "MatchFinished", 1, {
			[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = "Game - " .. gameId,
		})
	end)
	return { bonuses = bonuses, quests = quests }
end

function ProgressService.Queued(player: Player)
	local p = DataService.Get(player)
	if p and p.played == 0 then
		funnel(player, 2, "Joined a queue")
	end
end

-- True when this player hasn't finished this game before (shows the rules).
function ProgressService.MatchStarted(player: Player, gameId: string): boolean
	local p = DataService.Get(player)
	if not p then
		return false
	end
	if p.played == 0 then
		funnel(player, 3, "Started first match")
	end
	return p.playedBy[gameId] == nil
end

local handlers = {}

local function index(data, max: number): number?
	local i = type(data) == "table" and data.index
	if type(i) == "number" and i % 1 == 0 and i >= 1 and i <= max then
		return i
	end
	return nil
end

function handlers.ClaimQuest(player: Player, data)
	local p = DataService.Get(player)
	ensureDay(player, p)
	local i = index(data, #p.quests.list)
	local q = i and p.quests.list[i]
	if not q or q.claimed or q.progress < q.goal then
		DataService.Push(player)
		return { ok = false }
	end
	q.claimed = true
	grant(player, q)
	local text = Progression.RewardText(q)
	local all = true
	for _, other in ipairs(p.quests.list) do
		all = all and other.claimed
	end
	if all and not p.quests.bonusPaid then
		p.quests.bonusPaid = true
		p.spins += Progression.AllQuestsSpins
		text ..= " + ALL DONE: free Lucky Spin"
	end
	DataService.Push(player)
	return { ok = true, text = text }
end

function handlers.ClaimGift(player: Player, data)
	local p = DataService.Get(player)
	ensureDay(player, p)
	local i = index(data, #Progression.Gifts)
	local gift = i and Progression.Gifts[i]
	-- the client's clock can run a few seconds ahead of our 5 s ticks
	if not gift or p.gifts.claimed[tostring(i)] or p.gifts.seconds + TICK + 1 < gift.minutes * 60 then
		DataService.Push(player)
		return { ok = false, msg = "Not ready yet!" }
	end
	p.gifts.claimed[tostring(i)] = true
	grant(player, gift)
	DataService.Push(player)
	return { ok = true, text = Progression.RewardText(gift) }
end

-- Claims every unlocked level reward at once.
function handlers.ClaimLevels(player: Player)
	local p = DataService.Get(player)
	local texts = {}
	for _, r in ipairs(Progression.Levels) do
		local key = tostring(r.level)
		if p.level >= r.level and not p.levelClaimed[key] then
			p.levelClaimed[key] = true
			grant(player, r)
			table.insert(texts, Progression.RewardText(r))
		end
	end
	DataService.Push(player)
	if #texts == 0 then
		return { ok = false, msg = "Level up to unlock the next reward!" }
	end
	return { ok = true, text = table.concat(texts, " + ") }
end

-- The favourite prompt is shown once ever; remember that it was.
function handlers.AskedFavorite(player: Player)
	DataService.Get(player).askedFavorite = true
	return { ok = true }
end

-- The "what's new" screen was shown for this version.
function handlers.SeenUpdate(player: Player)
	DataService.Get(player).seenUpdate = Config.Version
	return { ok = true }
end

function ProgressService.Init(dataService)
	DataService = dataService
	DataService.BeforePush = ensureDay

	local function joined(player: Player)
		local p = DataService.WaitFor(player, 30)
		if p and p.played == 0 then
			funnel(player, 1, "Joined")
		end
	end
	Players.PlayerAdded:Connect(joined)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(joined, player)
	end

	task.spawn(function()
		while true do
			local waited = task.wait(TICK)
			for _, player in ipairs(Players:GetPlayers()) do
				local p = DataService.Get(player)
				if p then
					local oldDay = p.quests.day
					ensureDay(player, p)
					p.gifts.seconds += waited
					if oldDay ~= nil and oldDay ~= p.quests.day then
						DataService.Push(player)
						toast(player, "New daily quests are here!")
					end
				end
			end
		end
	end)
	return handlers
end

return ProgressService
